# Mock 管理平台

<!--
  简易陪测平台。用于在开发阶段验证检测器（probe）的各项功能，
  无需对接真实管理平台。实现所有检测器调用的 API，返回固定成功响应。
-->

## 概述

- **用途**: 检测器开发阶段的陪测，验证注册、认证、心跳、上报等流程
- **项目目录**: `cmd/mock-server/`，与检测器 `cmd/server/` 并列
- **运行方式**: `go run cmd/mock-server/main.go`（独立进程，不与检测器冲突）
- **实现原则**: 硬编码响应，无数据库。每个接口返回固定 JSON。可配置监听端口（默认 8443）
- **无 HTTPS**: 开发环境用 HTTP 即可（加 `--tls` 参数可选启用自签证书）
- **无 gzip**: Mock 平台接受但不强制 gzip，方便 curl 调试

## API 列表

### 检测器调用的接口（需全部实现）

| 接口 | 方法 | 说明 | Mock 行为 |
|------|------|------|----------|
| `/V2/register/reg_request` | POST | 注册 | 返回 `{"type":0,"message":"注册成功"}` |
| `/V2/register/re_reg_request` | POST | 重新注册 | 同 reg_request |
| `/V2/register/regstatus` | POST | 查询注册状态 | 返回 `{"type":0,"message":"成功"}`（直接通过） |
| `/V2/auth/login` | POST | 认证 | 返回 `{"type":0,"message":"认证成功"}`，响应头 Set-Cookie: `SESSION=mock-session-xxxx` |
| `/V2/heartbeat` | POST | 心跳 | 返回空数组 `[]`。可通过配置文件注入测试指令/策略 |
| `/V2/sys_manager/command_result` | POST | 指令结果上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/sys_manager/policy_result` | POST | 策略结果上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/sys_manager/report_policy` | POST | 策略上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/file_filter/keyword_filter/center_policy` | POST | 关键词告警上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/file_filter/md5_filter/center_policy` | POST | MD5 告警上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/system_status` | POST | 系统状态上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/business_status` | POST | 业务状态上报 | 返回 `{"type":0,"message":"上报成功"}` |
| `/V2/externded/data` | POST | 扩展数据上报 | 返回 `{"type":0,"message":"上报成功"}` |

### Mock 管理接口（调试用）

| 接口 | 方法 | 说明 |
|------|------|------|
| `/debug/config` | GET | 查看当前 mock 配置（注入的指令/策略） |
| `/debug/requests` | GET | 查看最近收到的请求列表（最近 20 条） |
| `/debug/set-heartbeat-response` | POST | 动态设置下次心跳响应内容（JSON 数组） |
| `/debug/reset` | POST | 重置所有状态 |

### 心跳响应注入

Mock 平台支持通过配置文件或 API 注入心跳响应，用于测试检测器的指令和策略处理：

- 配置文件方式：启动时读取 `mock-config.yaml`（可选），其中 `heartbeatResponse` 字段为 JSON 数组
- API 方式：`POST /debug/set-heartbeat-response` 动态设置
- 默认行为：返回空数组 `[]`

mock-config.yaml 示例：
```yaml
listen: ":8443"
heartbeatResponse: []
# 测试时改为:
# heartbeatResponse:
#   - type: "command"
#     cmd: "sync_time"
#     cmd_id: "cmd-001"
#   - type: "policy"
#     module: "keyword_filter"
#     version: "20240101_001"
#     cmd: "add"
#     num: 1
#     config: "<base64>..."
```

## 项目结构

```
cmd/mock-server/main.go     ← 主入口，创建 HTTP 路由，启动服务
internal/mock/
  handler.go                ← 所有 API handler 实现
  middleware.go              ← 请求日志中间件
  store.go                  ← 内存存储（请求记录、心跳响应）
```

## 实现要点

- **框架**: 使用标准库 `net/http`，不引入第三方路由库
- **Handler**: 每个接口一个 `http.HandlerFunc`，注册到 `http.DefaultServeMux` 或自定义 mux
- **Cookie**: auth/login 接口的响应头设置 `Set-Cookie: SESSION=mock-session-` + 随机后缀
- **日志**: 每个请求打印 `[时间] 方法 路径 状态码` 到 stdout
- **并发安全**: store.go 中的共享数据（请求记录、心跳响应）用 `sync.RWMutex` 保护
- **优雅退出**: 监听 SIGINT/SIGTERM，关闭 HTTP server
- **配置**: 支持命令行参数 `--listen :8443`，默认 `:8443`

## 数据模型（内存，不写 DB）

```go
// 请求记录
type RequestLog struct {
    Time       time.Time
    Method     string
    Path       string
    Body       string  // 请求体前 500 字符
    StatusCode int
}

// 心跳响应（可配置）
type HeartbeatResponse struct {
    mu       sync.RWMutex
    Response []map[string]interface{}
}
```

## 与检测器的配合

```
检测器 (cmd/server)                    Mock 平台 (cmd/mock-server)
     │                                        │
     ├─ POST /V2/register/reg_request ──────→ │ 返回 type:0
     ├─ POST /V2/register/regstatus ────────→ │ 返回 type:0
     ├─ POST /V2/auth/login ────────────────→ │ 返回 type:0 + Set-Cookie
     ├─ POST /V2/heartbeat ─────────────────→ │ 返回 [] (空，无指令)
     │   (每 60s 重复)                          │
     ├─ POST /V2/file_filter/... ───────────→ │ 返回 type:0
     ├─ POST /V2/system_status ─────────────→ │ 返回 type:0
     │                                        │
     │   # 测试指令下发:                         │
     │   curl -X POST /debug/set-heartbeat-response \
     │     -d '[{"type":"command","cmd":"sync_time","cmd_id":"test-1"}]'
     │                                        │
     ├─ POST /V2/heartbeat ─────────────────→ │ 返回注入的指令
     ├─ POST /V2/sys_manager/command_result → │ 返回 type:0
```

## 实现步骤

- [ ] 创建 `cmd/mock-server/main.go`，解析命令行参数，启动 HTTP server
- [ ] 实现 `internal/mock/store.go`，内存存储请求记录和心跳响应
- [ ] 实现 `internal/mock/middleware.go`，请求日志中间件
- [ ] 实现 `internal/mock/handler.go`，所有 13 个业务 API + 4 个调试 API
- [ ] 创建 `mock-config.yaml`，默认心跳空响应
- [ ] 添加单元测试 `internal/mock/handler_test.go`，用 `httptest` 测试各接口
- [ ] 验证：启动 mock 平台 → 检测器注册成功 → 心跳正常 → 上报成功
