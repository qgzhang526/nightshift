# API：用户注册

<!--
  API 规范文件模板。
  一个文件可以包含多个相关接口。
  命名建议： specs/api-<模块>.md（如 api-user.md, api-order.md）。

  请求/响应体支持两种格式，任选其一：

  格式 A（Markdown 表格）：
  | 字段 | 类型 | 必填 | 约束 | 说明 |
  |------|------|------|------|------|

  格式 B（Go struct + json tag，适合已有 Go 定义的项目）：
  ```go
  type RegisterRequest struct {
      Username string `json:"username"` // 3-64字符，必填
      Password string `json:"password"` // 6-128字符，必填
  }
  ```
  类型推断规则：
  - string/uint64/int/bool → 对应 JSON 类型
  - []T → array
  - struct 嵌套 → object
  - omitempty → 可选字段
  - 注释中的 "必填" / "required" → 必填
  - json tag 名 → 字段名

  特殊字段注释约定：
  - `// 对照表：1=值A, 2=值B` → agent 会将数字映射为对应含义
  - `// 可为 null` → 字段接受 null 值
  - `// 正则表达式` → 字段值是正则，agent 不会尝试解释其内容
  - `// object` 或 struct 嵌套 → JSON object 类型
  - `// 任意 key-value，不校验具体字段` → map，收到什么存什么
  - `map[string]interface{}` → 动态字段，无固定 schema

  ---
  鉴别响应（discriminated response）：
  当响应结构由某个字段值决定时，按字段值分段描述每种 variant。
  ```markdown
  ### 响应（根据 `type` 字段区分）
  #### type = "command" 时的响应
  ...（该 variant 的结构体）
  #### type = "policy" 时的响应
  ...（该 variant 的结构体）
  ```
  嵌套解码规则：
  - 字段值为 base64 → 标注"解码后为 JSON"，并给出解码后的结构
  - 解码后的结构由其他字段决定 → 继续按字段值分段
-->

## POST /api/auth/register

注册新用户。

### 认证
无需认证

### 请求头

<!--
  列出所有需要的 HTTP 请求头。表格格式。
  无特殊请求头时可省略此节。
-->
| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| Content-Type | string | 是 | 固定值 `application/json` |
| Cookie | string | 否 | 会话 Cookie，登录后的请求携带 |

### 请求体 (JSON)

<!-- 格式 A：Markdown 表格 -->
| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | 3-64 字符，字母数字下划线 | 登录名 |
| password | string | 是 | 6-128 字符 | 明文密码 |
| email | string | 否 | 合法邮箱格式 | 邮箱 |

<!-- 格式 B：Go struct（与上等价，二选一，删掉不用的） -->
```go
type RegisterRequest struct {
    Username string `json:"username"` // 3-64字符，字母数字下划线，必填
    Password string `json:"password"` // 6-128字符，必填
    Email    string `json:"email,omitempty"` // 合法邮箱格式，可选
}
```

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

---

## POST /api/auth/login

用户登录。

### 认证
无需认证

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

## POST /api/auth/logout

登出，使当前 token 失效。

### 认证
Bearer Token (JWT)

### 成功响应

- 状态码: **204 No Content**
- 无响应体

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 401 | UNAUTHORIZED | Token 无效或已过期 |

---

## 鉴别响应示例（POST /api/device/poll）

<!--
  当响应结构由某个字段决定时，按字段值分段描述。
  嵌套 base64 / 按 module 决定内容等复杂场景也照此展开。
-->

### 认证
API Key (Header: X-Api-Key)

### 请求体 (JSON)

```go
type PollRequest struct {
    DeviceID string `json:"device_id"` // 必填
    Seq      int    `json:"seq"`       // 必填
}
```

### 响应

<!--
  若响应为数组，标注"JSON 数组，元素由 type 区分"。
  若为单个对象，直接写鉴别结构。
-->
响应为 **JSON 数组**。数组中每条元素的字段由 `type` 决定，鉴别规则如下：

#### type = "command"

```go
type CommandResponse struct {
    Type  string      `json:"type"`             // 固定值 "command"
    Cmd   string      `json:"cmd"`              // 指令名，必填
    CmdID string      `json:"cmd_id"`           // 指令 ID，必填
    Param *ParamObject `json:"param,omitempty"` // object；cmd != "sync_time" 时存在，cmd = "sync_time" 时不存在
}

type ParamObject struct {
    SubModule string `json:"submodule"` // 子模块名
}
```

#### type = "policy"

```go
type PolicyResponse struct {
    Type    string `json:"type"`    // 固定值 "policy"
    Module  string `json:"module"`  // 策略模块名，如 "firewall", "keyword"
    Version string `json:"version"` // 策略版本号
    Cmd     string `json:"cmd"`     // 操作指令
    Num     int    `json:"num"`     // 配置条数
    Config  string `json:"config"`  // base64 编码的 JSON 列表，解码逻辑见下方
}
```

**Config 字段解码规则：**
Config 的值经 base64 解码后是 JSON 数组 `[{...}, {...}]`，每条记录的字段结构由 `module` 决定。

##### module = "firewall" 时 config 解码后的单条结构

```go
type FirewallConfigItem struct {
    IP     string `json:"ip"`     // 必填
    Port   int    `json:"port"`   // 必填
    Action string `json:"action"` // 必填, "allow" | "deny"
    Proto  string `json:"proto"`  // 可选, "tcp" | "udp", 默认 "tcp"
}
```

##### module = "baseline" 时 config 解码后的单条结构

```go
type BaselineConfigItem struct {
    CheckName  string `json:"check_name"`  // 必填
    Threshold  int    `json:"threshold"`   // 必填
    Interval   int    `json:"interval"`    // 必填, 秒
}
```

##### module = "keyword" 时 config 解码后的单条结构

```go
type KeywordConfigItem struct {
    RuleContent    string                 `json:"rule_content"`     // 正则表达式，agent 不解释其含义，直接存储
    FilterFileType []int                  `json:"filter_file_type"` // 列表，可为 null。对照表：1=doc, 2=txt, 3=pdf, 4=xls, 5=ppt
    FilterTypeSize *FilterTypeSizeObject  `json:"filter_type_size"` // object
    ExtendedFields map[string]interface{} `json:"extended_fields"`  // 任意 key-value，收到什么存什么，不校验具体字段
}

type FilterTypeSizeObject struct {
    MinSize int `json:"min_size"` // 最小大小，字节
    MaxSize int `json:"max_size"` // 最大大小，字节
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 401 | INVALID_API_KEY | API Key 无效 |
| 400 | INVALID_DEVICE_ID | 设备 ID 不存在 |

---

## 鉴别请求体示例（POST /api/task/create）

<!--
  场景：请求体中有一个 object 字段（如 detail）的结构由另一个字段（如 type）决定。
  type 有多个枚举值，每个值对应不同的 detail 对象结构。

  实现要点：
  - 先用 json.RawMessage 接收 detail，然后根据 type 二次解析
  - 每个 type 值对应一个独立的 detail 结构体
  - 用 switch/if-else 或 type→struct 映射表选择解析目标

  格式：列 type 对照表 + 每个 type 对应的 detail 结构体。
  如果 type 值很多（>5），建议先列表格做索引，再逐个展开结构体。
-->

请求体中的 `detail` 字段是 object，其结构由 `type` 字段决定。`type` 共有 6 个枚举值。

### type 与 detail 对照表

| type 值 | detail 结构体 | 说明 |
|---------|-------------|------|
| "create_user" | CreateUserDetail | 创建用户 |
| "update_policy" | UpdatePolicyDetail | 更新策略 |
| "send_report" | SendReportDetail | 发送报告 |
| "sync_config" | SyncConfigDetail | 同步配置 |
| "rotate_key" | RotateKeyDetail | 轮换密钥 |
| "notify_event" | NotifyEventDetail | 通知事件 |

### 认证
Bearer Token (JWT)

### 请求体 (JSON)

公共结构（外层）：
```go
type TaskCreateRequest struct {
    Type   string          `json:"type"`   // 鉴别字段，值见对照表，必填
    Detail json.RawMessage `json:"detail"` // 具体数据，结构由 type 决定，必填
    UserID string          `json:"user_id"` // 操作人 ID，必填
}
```

#### type = "create_user" 时 detail 的结构

```go
type CreateUserDetail struct {
    Username string `json:"username"` // 3-64字符，必填
    Role     string `json:"role"`     // "admin"|"operator"|"viewer"，必填
    Email    string `json:"email,omitempty"` // 可选
}
```

#### type = "update_policy" 时 detail 的结构

```go
type UpdatePolicyDetail struct {
    PolicyID   string          `json:"policy_id"`   // 必填
    FieldMask  []string        `json:"field_mask"`  // 需要更新的字段名列表，必填。如 ["name","matchRules","status"]
    NewValues  json.RawMessage `json:"new_values"`  // 新值，字段与 field_mask 一一对应，必填
}
```

#### type = "send_report" 时 detail 的结构

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| reportId | string (UUID) | 是 | | 报告 ID |
| channels | []string | 是 | 每项为 "https"\|"webhook"\|"email" | 发送通道，至少 1 个 |
| priority | integer | 否 | 1-5，默认 3 | 优先级 |

#### type = "sync_config" 时 detail 的结构

```go
type SyncConfigDetail struct {
    Module   string `json:"module"`   // 模块名，"firewall"|"keyword"|"baseline"，必填
    FullSync bool   `json:"full_sync"` // 是否全量同步，必填
    Since    int64  `json:"since,omitempty"` // 增量同步起始时间戳（unix 毫秒），full_sync=false 时必填
}
```

#### type = "rotate_key" 时 detail 的结构

```go
type RotateKeyDetail struct {
    KeyID    string `json:"key_id"`    // 密钥 ID，必填
    NewAlgo  string `json:"new_algo"`  // 新算法，"SM2"|"RSA2048"|"ECDSA"，必填
    GraceMin int    `json:"grace_min"` // 新旧密钥并存宽限期（分钟），可选，默认 60
}
```

#### type = "notify_event" 时 detail 的结构

<!-- 如果 detail 又嵌套了一层鉴别，继续展开 -->
```go
type NotifyEventDetail struct {
    EventType  string          `json:"event_type"`  // "alert"|"report"|"maintenance"，必填
    EventData  json.RawMessage `json:"event_data"`  // 事件数据，结构由 event_type 决定，必填
    Urgent     bool            `json:"urgent"`      // 是否紧急，可选
}
```

##### event_type = "alert" 时 event_data 的结构
```go
type AlertEventData struct {
    Severity string `json:"severity"` // "critical"|"warning"|"info"，必填
    Message  string `json:"message"`  // 告警消息，必填
    Source   string `json:"source"`   // 告警来源，必填
}
```

##### event_type = "report" 时 event_data 的结构
```go
type ReportEventData struct {
    ReportID string `json:"report_id"` // 报告 ID，必填
    Format   string `json:"format"`    // "json"|"pdf"|"csv"，必填
}
```

##### event_type = "maintenance" 时 event_data 的结构
```go
type MaintenanceEventData struct {
    StartAt  int64  `json:"start_at"`  // 维护开始时间（unix 秒），必填
    EndAt    int64  `json:"end_at"`    // 维护结束时间（unix 秒），必填
    Scope    string `json:"scope"`     // 影响范围描述，必填
}
```

### 实现提示

```
// 解析伪代码
func (req *TaskCreateRequest) ParseDetail() (interface{}, error) {
    switch req.Type {
    case "create_user":
        var d CreateUserDetail
        json.Unmarshal(req.Detail, &d)
        return d, nil
    case "update_policy":
        var d UpdatePolicyDetail
        json.Unmarshal(req.Detail, &d)
        return d, nil
    // ... 其他 case
    default:
        return nil, fmt.Errorf("unknown type: %s", req.Type)
    }
}
```

### 成功响应

- 状态码: **200 OK**

```json
{
  "taskId": "uuid-string",
  "status": "accepted",
  "createdAt": "2026-01-01T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 400 | INVALID_TYPE | type 值不在允许范围内 |
| 400 | INVALID_DETAIL | detail 结构与 type 不匹配（字段缺失/类型错误） |
| 401 | UNAUTHORIZED | Token 无效或已过期 |

---

## 共享请求体示例（多 API 复用同一请求体）

<!--
  场景：多个 API 的请求体格式完全相同，仅 URI 不同。
  不适合每个 API 各自复制一份请求体描述（维护成本高，容易遗漏）。

  方案：定义一个可复用的请求体模板，各 API 用 "请求体：同 <模板名>" 引用。
  可以用 Markdown 表格或 Go struct，与普通请求体格式一致。
-->

多个 API 共用同一个请求体。定义一次，其他地方引用即可。

### 共享请求体：CommonEventRequest

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| eventId | string (UUID) | 是 | | 事件唯一 ID |
| timestamp | int64 | 是 | unix 毫秒 | 事件发生时间 |
| source | string | 是 | 1-128 字符 | 事件来源 |
| level | string | 是 | "DEBUG"\|"INFO"\|"WARN"\|"ERROR"\|"FATAL" | 事件级别 |
| message | string | 是 | 1-4096 字符 | 事件内容 |
| metadata | object | 否 | 任意 key-value | 扩展字段 |

Go struct 等价定义：
```go
type CommonEventRequest struct {
    EventID   string                 `json:"event_id"`   // UUID，必填
    Timestamp int64                  `json:"timestamp"`  // unix 毫秒，必填
    Source    string                 `json:"source"`     // 1-128字符，必填
    Level     string                 `json:"level"`      // DEBUG|INFO|WARN|ERROR|FATAL，必填
    Message   string                 `json:"message"`    // 1-4096字符，必填
    Metadata  map[string]interface{} `json:"metadata,omitempty"` // 可选
}
```

### 使用该请求体的 API

以下 API 均使用 `CommonEventRequest` 作为请求体，仅 URI 和含义不同：

#### POST /api/events/ingest
接收事件。**请求体：同 CommonEventRequest**

- 成功响应: 204 No Content
- 错误响应: 400 INVALID_EVENT / 401 UNAUTHORIZED

#### POST /api/events/replay
重放事件（用于回溯）。**请求体：同 CommonEventRequest**

- 成功响应: 202 Accepted `{ "replayId": "uuid" }`
- 错误响应: 400 INVALID_EVENT / 404 SOURCE_NOT_FOUND

#### POST /api/events/test
发送测试事件（用于调试）。**请求体：同 CommonEventRequest**（`source` 自动加 "test_" 前缀）

- 成功响应: 200 OK `{ "delivered": true, "echo": <事件对象> }`
- 错误响应: 400 INVALID_EVENT

### 变体：共享请求体有小差异时

如果某个 API 的请求体大部分相同但有少量增减，标注差异即可：
```
请求体：同 CommonEventRequest，外加字段：
| ttl | integer | 否 | 事件有效期（秒），默认 3600 |
```
或：
```
请求体：同 CommonEventRequest，但以下字段不需要：
- eventId（服务端自动生成）
- source（从 token 中提取）
```
