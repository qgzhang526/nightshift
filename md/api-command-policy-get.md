# API：指令与策略获取

<!--
  检测器向管理平台指令与策略获取
-->

## POST /V2/heartbeat

检测器定时向管理平台请求(无请求体)，每分钟1次，在响应消息正文中获取到控制指令和策略消息等

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Accept-Encoding | String | 压缩编码格式 | gzip |
| Cookie | String | 文本类型 | “SESSION=xxxxxx” |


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
  Module  string `json:"module"`  // 策略模块名，最长128字节
  Version string `json:"version"` // 策略版本号，最长64字节
  Cmd     string `json:"cmd"`     // 操作指令，取值为add(增加)、del(删除)、reset(全量)三者中的一个
  Num     int    `json:"num"`     // 配置条数
  Config  string `json:"config"`  // base64 编码的 JSON 列表，解码逻辑见下方
}
```

**Config 字段解码规则：**
Config 的值经 base64 解码后是 JSON 数组 `[{...}, {...}]`，每条记录的字段结构由 `module` 决定。

##### module = "keyword_filter" 时 config 解码后的单条结构

```go
type KeywordConfigItem struct {
  RuleId         int64                  `json:"rule_id"`          // 必填
  RuleContent    string                 `json:"rule_content"`     // 必填，正则表达式，agent 不解释其含义，直接存储，最长512字节
  RuleDesc       string                 `json:"rule_desc"`        // 可选，最长128字节
  MinMatchCount  int                    `json:"min_match_count"`  // 默认值为1
  FilterFileType []int                  `json:"filter_file_type"` // 列表，可为 null。对照表：1=文档, 2=图片, 3=文本, 4=压缩包, 5=邮件
  FilterTypeSize *FilterTypeSizeObject  `json:"filter_type_size"` // object
  ExtendedFields map[string]interface{} `json:"extended_fields"`  // 任意 key-value，收到什么存什么，不校验具体字段
}

type FilterTypeSizeObject struct {
    MinSize int `json:"min_size"` // 最小大小，KB
    MaxSize int `json:"max_size"` // 最大大小，KB
}
```

##### module = "md5_filter" 时 config 解码后的单条结构

```go
type Md5FilterConfigItem struct {
	RuleId         int64                  `json:"rule_id"`           //必填
	RuleType       int                    `json:"rule_type"`         //必填。对照表：0=MD5,1=SM3
  RuleContent    string                 `json:"rule_content"`     // 必填，最长128字节
	RuleDesc       string                 `json:"rule_desc"`        // 可选，最长128字节
  ExtendedFields map[string]interface{} `json:"extended_fields"`  // 任意 key-value，收到什么存什么，不校验具体字段 
}
```
