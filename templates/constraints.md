# 非功能约束

<!--
  技术栈之外的非功能需求：安全、性能、合规、部署等硬性约束。
  agent 在架构设计、选型、实现时必须遵守。
-->

## 1. 安全约束

### 国密算法支持

- 上报通道 HTTPS 必须支持**国密算法（SM2/SM3/SM4）与国际标准 TLS 双栈可选**
- 默认行为：服务端协商（auto），服务端同时支持 GM 和 TLS 证书时优先使用 GM
- 实现方式：
  - 使用支持国密套件的 TLS 库（如 Tongsuo / GmSSL）
  - 配置项 `crypto` 支持三个值：`gm`（仅国密）、`tls`（仅国际标准）、`auto`（服务端协商）
  - 证书管理：GM 证书和 TLS 证书分开存储，支持独立更新
- 降级策略：国密握手失败时，若配置为 `auto` 则回退 TLS；若配置为 `gm` 则报错并重试
- 证书固定（可选）：可通过 `certFingerprint` 配置服务端证书 SHA256 指纹，防止中间人攻击

### 其他安全要求

- 用户密码：bcrypt + salt，cost ≥ 10
- JWT token：RS256 签名，过期时间 ≤ 24h，支持 refresh token
- API Key（日志接收端）：独立密钥，可配置有效期和来源 IP 白名单
- 敏感字段脱敏：日志 metadata 中的 ip、phone 等字段上报前脱敏处理
- SQL 注入防护：全部使用参数化查询 / ORM
- 日志中不得包含密码、token、API Key 等敏感信息

## 2. 性能约束

| 指标 | 目标值 |
|------|--------|
| 日志接收吞吐 | ≥ 1000 条/秒（单实例） |
| 策略匹配延迟 | P99 < 50ms |
| 上报延迟 | 聚合窗口结束后 1 分钟内完成上报 |
| API 响应时间 | P95 < 200ms |
| 并发用户数 | 50（前端操作） |

## 3. 数据约束

- 原始日志保留 30 天，到期自动归档或删除
- 策略变更历史永久保留
- 上报记录保留 90 天
- 数据库：优先使用 PostgreSQL（JSON 字段支持好）

## 4. 高可用约束

- 日志接收端支持水平扩展，无状态设计
- 策略配置变更后 30 秒内所有实例生效
- 上报失败自动重试：指数退避，最多 3 次，间隔 1m/5m/15m
- 服务重启后未完成的上报任务可恢复

## 5. 部署约束

- 操作系统：Linux Ubuntu 24.04 LTS
- 运行时：Go 1.22+（`apt install golang-go` 或手动安装）
- 内网环境，无需公网访问
- 容器化部署（Docker）或直接编译二进制部署
- 环境变量管理敏感配置（数据库连接串、JWT 密钥、API Key）
- 日志接收端口与 API 端口分离（如接收端 :8080，API 端 :3000）
- 无前端页面，所有功能通过后端 API 提供
- 编译目标：`GOOS=linux GOARCH=amd64 go build`

## 6. 离线依赖管理

内网环境无法直接 `go get` 下载依赖，采用 Go vendor 模式管理：

- **依赖管理方式**：`go mod vendor`，`vendor/` 目录提交到 git
- **禁止行为**：禁止在代码中直接 `import` 未纳入 vendor 的第三方包
- **缺少依赖时**：opencode 会在编码前根据 specs 做依赖预审计，一次性生成完整的缺少依赖清单到 `.nightshift/deps-needed.txt`，目标是**一轮补齐所有依赖**，而非逐个发现逐个等待。依赖充足的代码先推进，缺依赖的任务标记 `[阻塞: 缺少依赖]`。由人工在联网机下载后执行 `go mod vendor` 更新 vendor 目录
- **构建命令**：始终使用 `go build -mod=vendor ./...`
- **测试命令**：始终使用 `go test -mod=vendor ./...`
- **导入新依赖的流程**：
  1. opencode 在代码中 import，并写入 `.nightshift/deps-needed.txt`
  2. 人看到文件后，在联网机上 `go get <包名>`，然后 `go mod vendor`，将 vendor/ 更新提交
  3. 下一次会话 opencode 即可正常编译

### deps-needed.txt 格式

```
# 每行一个依赖：包名 + 版本
github.com/gin-gonic/gin v1.9.1
github.com/go-playground/validator/v10 v10.14.0
github.com/rs/zerolog v1.33.0
```
