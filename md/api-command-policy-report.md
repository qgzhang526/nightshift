# API：指令与策略响应上报

<!--
  检测器向管理平台上报指令与策略的执行响应
-->

## POST /V2/sys_manager/command_result

检测器对指令执行情况跟踪审计的上报


### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)

```go
type CommandResult struct {
  Time              string      `json:"time"`             //格式为YYYY-MM-DD HH:mm:ss
  Type              string      `json:"type"`             // 指令类型，最长128字节，取值command或者extend_command_xx,其中xx表示厂商ID
  Cmd               string      `json:"cmd"`              // 指令名，最长128字节
  CmdID             string      `json:"cmd_id"`           // 指令 ID，最长128字节
  Result            int         `json:"result"`           // 执行结果，对照表：0=成功，1=失败
  Message           string      `json:"msg_content"`      // 执行结果描述，最长128字节，result为1时，说明失败原因，result为0时，固定为“成功”
  Detail            []string    `json:"detail"`           // 指令执行详情内容
}
```

### 响应

```json
{
  "type": 0,              //对照表：0=成功，1=失败
  "message": "上报成功",   //最长512字节
}
```

---
## POST /V2/sys_manager/policy_result

检测器对策略执行情况跟踪审计的上报

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)

```go
type PolicyResult struct {
  Time              string      `json:"time"`             // 格式为YYYY-MM-DD HH:mm:ss
  Type              string      `json:"type"`             // 指令类型，最长128字节，取值policy或者extend_xx_policy,其中xx表示厂商ID
  Cmd               string      `json:"cmd"`              // 指令名，最长64字节
  Module            string      `json:"module"`           // 策略类型，最长128字节
  Version           int         `json:"version"`          // 管理平台下发的任务ID信息
  Success           []int       `json:"success"`          // 成功执行的策略ID列表
}
```
### 响应

```json
{
  "type": 0,              //对照表：0=成功，1=失败
  "message": "上报成功",   //最长512字节
}
```
---

## POST /V2/sys_manager/report_policy

检测器对生效策略进行上报。策略生效状态上报是根据接收到的策略生效上报指令，将所有或特定模块的策略内容上报管理系统。当敬爱南侧其与管理平台无法连接时，缓存策略生效状态上报数据，等连接建立后统一上报

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)

```go
type ReportPolicy struct {
  Time              string      `json:"time"`             //格式为YYYY-MM-DD HH:mm:ss,状态数据采集时间
  CmdID             string      `json:"cmd_id"`           // 管理平台下发的指令 ID
  PolicyStatus      []map[string]interface{} `json:"policy_status"` //策略生效状态
}
```
### 响应

```json
{
  "type": 0,              //对照表：0=成功，1=失败
  "message": "上报成功",   //最长512字节
}
```