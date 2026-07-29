# API：涉密信息告警数据上报

<!--
  检测器向管理平台上报涉密信息告警数据
-->

## POST /V2/file_filter/keyword_filter/center_policy

关键词检测

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |

### 请求体 (JSON)

```go
type SecretInfoAlert struct{
  Id                int32          `json:"id"`
  Time              string         `json:"time"`          //格式为YYYY-MM-DD HH:mm:ss
	RuleId            int32          `json:"rule_id"` 
	RuleDesc          string         `json:"rule_desc"`     //最长128字节
	FilterType        int16          `json:"filter_type"`   //对照表：1=关键词检测, 2=文件MD5检测, 3=电子文件密级标志涉密信息检测, 4=密级标志涉密信息检测, 5=其他检测类型
	FileSummary       string         `json:"file_summary"`  //可为 null,最长1024字节，告警文件摘要
	FileMd5           string         `json:"file_md5"`      //最长64字节
	FileInpath        string         `json:"file_inpath"`   //可为 null,最长512字节，告警文件路径
	FileName          string         `json:"file_name"`     //最长128字节，告警文件名
	FileSize          int16          `json:"file_size"`     //KB，告警文件大小
	FileType          string         `json:"file_type"`     //最长32字节，文件实际格式，统一为大写字母，不包含“.”，例如DOC
	TransmitTime      string         `json:"transmit_time"` //格式为YYYY-MM-DD HH:mm:ss，文件传播时间
	FileDesc          string         `json:"file_desc"`     //可为 null,最长512字节，命中关键词的上下内容个20个文件，字段内容为空值或未能取到该字段时，该字段填充为null
	FileSource        string         `json:"file_source"`   //最长256字节，通过http、ftp、smb、网盘等协议下载文件时的文件来源为URL地址，通过邮件、即时通信传输文件时填写发送文件的账号
	Sip               string         `json:"sip"`           //源IPV4或者IPV6
	Sport             int16          `json:"sport"`         //源端口
	Smac              string         `json:"smac"`          //源MAC地址，最长18字节
	Dip               string         `json:"dip"`           
	Dport             int16          `json:"dport"`
	Dmac              string         `json:"dmac"`
	FileDirection     int16          `json:"file_direction"`//文件传输方向（对于FTP、TFTP类的应用，文件传输方向应与控制连接一致）,对照表：1=发送方向, 2=接收方向, 3=未知方向
	Sender            string         `json:"sender"`        //发送者信息，最长128字节
	Receiver          string         `json:"receiver"`      //接收者信息，最长256字节，当有多个接受者时，用";"连接
  AppProtocol       string         `json:"app_protocol"`  //应用层协议，如HTTP、SMTP、POP3等
	AppName           string         `json:"app_name"`      //软件或服务名称
	PayloadType       string         `json:"payload_type"`  //筛选数据负载类型，对照表：1=Web(WEB相关协议),2=Dns（DNS协议）,3=Email（邮件类协议）,4=Netdisk（网盘类应用）,5=Filetransfer（文件传输类应用）,6=IM（即时通信类应用）,99=Other(其他类型负载)
	PayloadDetail     map[string]interface{}         `json:"payload_detail"`//筛选数据负载详情
	ExtendFields      map[string]interface{}         `json:"extend_fields"`
}
```

**PayloadDetail 字段解码规则：**
PayloadDetail是object对象类型，字段结构由 `PayloadType` 决定。

#### PayloadTypedule = 1 时

```go
type WebItem struct {
  Domain          string                  `json:"domain"`          // 必填,最长256字节，host字段内容
  Uri             string                 `json:"uri"`             // 必填，最长512字节,包含路径和参数
  Method          string                 `json:"rule_desc"`       // 必填，最长32字节
  RetCode         int                    `json:"ret_code"`        // HTTP返回码
  UserAgent       string                 `json:"user_agent"`      //最长64字节，请求的user_agent
  Cookie          string                 `json:"cookie"`          //最长128字节，请求的cookie信息
  Server          string                 `json:"server"`          //最长64字节，服务端的server信息
  Referer         string                 `json:"referer"`         //最长256字节，引用页
}
```

#### PayloadTypedule = 2 时

```go
type DnsItem struct {
  DnsType             int                  `json:"dns_type"`          // 必填,对照表：1=请求,2=响应,3=双向
  DnsHost             string               `json:"uri"`               // 必填，最长256字节,dns请求域名
  DnsQueryType        int                  `json:"dns_query_type"`    // 必填,对照表：1=A,2=NS,3=CNAME,4=MX,5=TXT,6=AAAA
  DnsResp             string               `json:"dns_resp"`          // 最长512字节，仅包含dns_query_type要求类型的应答内容，多个结果以逗号分隔
}
```

#### PayloadTypedule = 3 时

```go
type EmailItem struct {
  Sender             string                  `json:"sender"`                 // 必填,最长128字节，邮件发送者
  Receiver           string                  `json:"receiver"`               // 必填，最长512字节，邮件接收者，多个时以逗号分隔
  Cc                 string                  `json:"cc"`                     // 最长512字节，邮件抄送者，多个时以逗号分隔
  Bcc                string                  `json:"bcc"`                    // 最长512字节，邮件抄送者，多个时以逗号分隔
  Subject            string                  `json:"sender"`                 // 最长128字节，邮件主题
  Authinfo           *AuthinfoObject         `json:"authinfo"`               // 邮件客户端在认证过程中的交互信息
}

type AuthinfoObject struct{
  MailFrom          string                  `json:"mail_from"`              //MAIL FROM命令提交的邮件发送者
  RcptTo            string                  `json:"rcpt_to"`                //RCPT TO命令提交的邮件接收者
  Ehlo              string                  `json:"ehlo"`                   //EHLO命令提交的IP信息
}
```

#### PayloadTypedule = 4 时

```go
type FiletransferItem struct {
  account           string                  `json:"account"`                 // 最长32字节，FTP账号
  pwd               string                  `json:"pwd"`                     // 最长32字节，FTP密码
  path              string                  `json:"path"`                    // 最长128字节，文件在服务器上的路径信息
}
```

#### PayloadTypedule = 5 时

```go
type ImItem struct {
  Sender            string                  `json:"sender"`                 // 最长128字节，发送者
  Receiver          string                  `json:"receiver"`               // 最长512字节，接收者，多个时以逗号分隔
  account           string                  `json:"account"`                // 最长128字节，IM账号
  MsgContent        string                  `json:"msg_content"`            // 聊天内容
}
```

#### PayloadTypedule = 6 时

```go
type NetdiskItem struct {
  account           string                  `json:"account"`                // 最长128字节，网盘账户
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
## POST /V2/file_filter/md5_filter/center_policy

文件md5检测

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
  "type": 0,              //对照表：0=成功，1=失败
  "message": "上报成功",   //最长512字节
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

---

## POST /V2/file_filter/security_classification_level_filter/inner_policy

电子文件密级标志检测

### 请求体 (JSON)

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | | 登录名 |
| password | string | 是 | | 明文密码 |

### 成功响应

- 状态码: **200 OK**

```json
{
  "userId": "uuid-string",
  "username": "testuser",
  "role": "viewer",
  "token": "jwt-access-token",
  "refreshToken": "jwt-refresh-token",
  "expiresAt": "2026-01-02T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 401 | INVALID_CREDENTIALS | 用户名或密码错误 |
| 403 | ACCOUNT_DISABLED | 账号已被禁用 |

---

## POST /V2/file_filter/secret_level_detect/inner_policy

密级标志检测

### 请求体 (JSON)

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | | 登录名 |
| password | string | 是 | | 明文密码 |

### 成功响应

- 状态码: **200 OK**

```json
{
  "userId": "uuid-string",
  "username": "testuser",
  "role": "viewer",
  "token": "jwt-access-token",
  "refreshToken": "jwt-refresh-token",
  "expiresAt": "2026-01-02T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 401 | INVALID_CREDENTIALS | 用户名或密码错误 |
| 403 | ACCOUNT_DISABLED | 账号已被禁用 |

---

## POST /V2/file_filter/official_format_detect/inner_policy

公文板式检测

### 请求体 (JSON)

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | | 登录名 |
| password | string | 是 | | 明文密码 |

### 成功响应

- 状态码: **200 OK**

```json
{
  "userId": "uuid-string",
  "username": "testuser",
  "role": "viewer",
  "token": "jwt-access-token",
  "refreshToken": "jwt-refresh-token",
  "expiresAt": "2026-01-02T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 401 | INVALID_CREDENTIALS | 用户名或密码错误 |
| 403 | ACCOUNT_DISABLED | 账号已被禁用 |