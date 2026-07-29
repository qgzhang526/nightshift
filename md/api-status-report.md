# API：状态数据上报

<!--
  检测器向管理平台上报自身状态
-->

## POST /V2/system_status

检测器向管理平台上报自身系统运行状态

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Accept-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)


```go
type cpu struct {
	PhysicalId     int              `json:"physical_id"`        //必填，CPU ID
	CpuUsage       int              `json:"cpu_usage"`          //必填，CPU使用百分比，取值0-100
}
type RegisterInfo struct {
	Mem            int              `json:"mem"`                //必填，内存使用率，取值0-100
	Cpu            []cpu            `json:"cpu_info"`           //必填，CPU信息
	Disk           int              `json:"disk"`               //必填，磁盘可用空间，单位GB
  Time           string           `json:"time"`               //格式为YYYY-MM-DD HH:mm:ss
  Did            string           `json:"did"`                //当检测器由多台服务器组成时，表示服务器的编号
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
## POST /V2/business_status
检测器对策略执行情况跟踪审计的上报

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Accept-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | 3-64 字符，字母数字下划线 | 登录名 |
| password | string | 是 | 6-128 字符 | 明文密码 |
| email | string | 否 | 合法邮箱格式 | 邮箱 |

### 成功响应

- 状态码: **201 Created**

```json
{
  "userId": "uuid-string",
  "username": "testuser",
  "email": "test@example.com",
  "role": "viewer",
  "createdAt": "2026-01-01T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 400 | USERNAME_TAKEN | 用户名已被占用 |
| 400 | INVALID_USERNAME | 用户名格式不合法 |
| 400 | WEAK_PASSWORD | 密码不符合强度要求 |
| 400 | INVALID_EMAIL | 邮箱格式不合法 |

```json
{
  "error": {
    "code": "USERNAME_TAKEN",
    "message": "用户名已被占用"
  }
}
```
