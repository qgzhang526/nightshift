# 策略规则与内部业务

<!--
  检测器不定义自己的策略 DSL。策略由管理平台通过心跳接口下发，检测器被动接收和执行。
  
  下发流程: 心跳响应 → type="policy" → module 区分 keyword_filter / md5_filter
  操作类型: cmd = add(新增) / del(删除) / reset(全量替换)
  存储位置: KeywordRule 表 / Md5Rule 表（见 models.md）
  通信格式: HTTPS + gzip，Cookie 认证（见 communicate-protocol.md）
-->

## 1. 关键词策略 (keyword_filter)

管理平台下发 config 字段经 base64 解码后为 JSON 数组，单条结构:

| 字段 | 类型 | 说明 | agent 实现提示 |
|------|------|------|---------------|
| rule_id | int64 | 规则 ID | 唯一索引，按此字段执行 del 操作 |
| rule_content | string(512) | 正则表达式 | 用 `regexp.Compile()` 编译，对文件内容逐行匹配 |
| rule_desc | string(128) | 规则描述 | 仅存储，不参与匹配逻辑 |
| min_match_count | int | 最小命中次数 | 默认 1，文件内容命中 ≥ 此值才生成告警 |
| filter_file_type | []int | 文件类型过滤 | 可为 null。对照表: 1=文档 2=图片 3=文本 4=压缩包 5=邮件。agent 需根据文件扩展名判断类型 |
| filter_type_size | object | 大小过滤 | { min_size: int(KB), max_size: int(KB) }，文件大小不在范围内则跳过 |
| extended_fields | map | 扩展字段 | 任意 key-value，收到什么存什么，不校验 |

操作逻辑:
- cmd="add" → INSERT INTO keyword_rules
- cmd="del" → DELETE FROM keyword_rules WHERE rule_id = ?
- cmd="reset" → DELETE ALL + INSERT ALL（全量替换）

## 2. 哈希策略 (md5_filter)

管理平台下发 config 字段经 base64 解码后为 JSON 数组，单条结构:

| 字段 | 类型 | 说明 | agent 实现提示 |
|------|------|------|---------------|
| rule_id | int64 | 规则 ID | 唯一索引 |
| rule_type | int | 哈希类型 | 0=MD5(用 crypto/md5), 1=SM3(用 gmsm/sm3) |
| rule_content | string(128) | 哈希值 | 与文件计算的哈希值做字符串比对 |
| rule_desc | string(128) | 规则描述 | 仅存储 |
| extended_fields | map | 扩展字段 | 任意 key-value |

操作逻辑同 keyword_filter: add→INSERT, del→DELETE, reset→全量替换

## 3. 指令类型 (command)

<!-- 心跳响应中 type="command" 的元素 -->

| 字段 | 类型 | 说明 |
|------|------|------|
| cmd | string(128) | 指令名: sync_time / delete_backlog / upgrade 及其他扩展指令 |
| cmd_id | string(128) | 指令 ID，上报结果时回传 |
| param | object | 指令参数，cmd="sync_time" 时不存在(submodule 字段)，其他指令时存在 |
执行结果上报见 api-command-policy-report.md。

## 4. 内部业务流程


基于 flow-*.md 和 api-*.md 定义的检测器运行时进程。每个进程对应一个后台 goroutine。

### 进程：注册与认证循环

- **类型**: 事件驱动（启动时执行 + cookie 过期/失败后重新执行）
- **触发条件**: 程序启动时首次执行；心跳返回 401 或 cookie 过期时重新执行
- **输入**: config.yaml 中的 `platform.url`、`detector.softVersion`、设备硬件信息
- **处理逻辑**:
  ```
  步骤1: 注册 POST /V2/register/reg_request
    ├─ 请求体: softVersion + interface + memTotal + cpuInfo + diskInfo +
    │          organs + address + addressCode + contact + memo + publicIpAddress
    ├─ 请求头: User-Agent, Content-Type: application/json, Content-Encoding: gzip
    ├─ 响应 type=0 → 成功，进入步骤2
    └─ 响应 type=1 → 失败。retry(60s间隔, 最多3次)
       3次全失败 → 等待10min后重试

  步骤2: 轮询注册状态 POST /V2/register/regstatus
    ├─ 响应 type=0 → 审核通过，进入步骤3
    ├─ 响应 type=1 → 拒绝，写ERROR日志，60s后回到步骤1重新注册
    └─ 响应 type=2 → 审核中，sleep(10s)，最多30次(5分钟)
       30次仍为审核中 → [流程失败]

  步骤3: 认证 POST /V2/auth/login
    ├─ 请求体: softVersion + interface + memTotal + cpuInfo + diskInfo
    ├─ 响应 type=0 → 认证成功
    │   └─ 从响应头 Set-Cookie 提取 SESSION=xxx，保存到 RegisterAuth 表
    └─ 响应 type=1 → 认证失败，回到步骤1重新注册

  会话过期 → 心跳返回401 → 回到步骤1重新执行全流程
  ```
- **输出**: Cookie session（RegisterAuth.cookieSession）+ 状态（RegisterAuth.registerStatus）
- **异常处理**: 网络不通指数退避(10s/60s/5min)；连续3次失败记ERROR日志，等待30min后重试
- **与 API 的交互**: `POST /V2/register/reg_request`、`POST /V2/register/regstatus`、`POST /V2/auth/login`

### 进程：心跳循环

- **类型**: 常驻守护（定时循环）
- **触发条件**: 认证成功后启动，每60秒执行
- **输入**: Cookie session
- **处理逻辑**:
  ```
  步骤1: 发送心跳 POST /V2/heartbeat（无请求体）
    ├─ 请求头: Cookie: SESSION=xxx, Accept-Encoding: gzip
    ├─ 响应 200 → 解析 JSON 数组 → 进入步骤2
    ├─ 响应 401 → session过期 → 触发「注册与认证循环」
    └─ 其他错误 → 记录错误，60s后重试

  步骤2: 遍历响应数组，按 type 分发:
    ├─ type="command" → { cmd, cmdId, param }
    │   └─ 派发给「指令执行」进程
    └─ type="policy" → { module, version, cmd, num, config }
        └─ 派发给「策略管理」进程

  步骤3: 收集待上报数据:
    ├─ CommandTask 表中 status=1(已完成)且未上报的记录
    ├─ PolicyReport 表中 status=0(未上报)的记录
    └─ Alert 表中 status=0(未上报)的记录
    本次心跳不携带这些（各行独立上报），仅检查积压
  ```
- **输出**: 指令和策略数据；触发指令执行、策略管理等子进程
- **异常处理**: 心跳失败不中断循环
- **与 API 的交互**: `POST /V2/heartbeat`

### 进程：指令执行

- **类型**: 事件驱动（心跳接收到 command 时触发）
- **触发条件**: 心跳响应中包含 type="command" 的元素
- **输入**: { cmd, cmdId, param }
- **处理逻辑**:
  ```
  步骤1: 写入 CommandTask 表 status=0(待执行)

  步骤2: 根据 cmd 分派:
    ├─ sync_time → 调用系统命令同步时间
    ├─ delete_backlog → 清理积压数据
    ├─ upgrade → 执行升级
    └─ 扩展指令 → 按配置执行

  步骤3: 记录结果 → 更新 CommandTask: status=1|2, msg_content, detail

  步骤4: 上报 POST /V2/sys_manager/command_result
    └─ 请求体: { time, type, cmd, cmdId, result, msg_content, detail }
    └─ 请求头: Cookie, Content-Encoding: gzip
    └─ 失败 → 下次心跳时重试
  ```
- **输出**: CommandTask 表；API 上报
- **与 API 的交互**: `POST /V2/sys_manager/command_result`

### 进程：策略管理

- **类型**: 事件驱动（心跳接收到 policy 时触发）
- **触发条件**: 心跳响应中包含 type="policy" 的元素
- **输入**: { module, version, cmd(add|del|reset), num, config(base64) }
- **处理逻辑**:
  ```
  步骤1: config → base64解码 → JSON数组

  步骤2: 按 module 分类处理:
    ├─ keyword_filter:
    │   每条: { ruleId, ruleContent, ruleDesc, minMatchCount,
    │           filterFileType, minSize, maxSize, extendedFields }
    │   按 cmd: add→INSERT, del→DELETE WHERE ruleId, reset→清除全表后INSERT
    └─ md5_filter:
        每条: { ruleId, ruleType(0=MD5/1=SM3), ruleContent, ruleDesc, extendedFields }
        按 cmd: add→INSERT, del→DELETE WHERE ruleId, reset→清除全表后INSERT

  步骤3: 上报策略执行结果
    ├─ POST /V2/sys_manager/policy_result
    │   请求体: { time, type, cmd, module, version, success: [成功的ruleId数组] }
    └─ 失败 → 缓存，下次心跳重试

  步骤4: 策略生效上报（收到 report_policy 指令时触发）
    ├─ POST /V2/sys_manager/report_policy
    │   请求体: { time, cmdId, policyStatus: [当前所有规则] }
    └─ 失败 → 写入 PolicyReport 表缓存，连接恢复后补报
  ```
- **输出**: KeywordRule 表 + Md5Rule 表更新；API 上报
- **与 API 的交互**: `POST /V2/sys_manager/policy_result`、`POST /V2/sys_manager/report_policy`

### 进程：涉密信息检测与告警上报

<!--
  filterType 共 5 种，分为两类：
  策略驱动（有策略表、可配置规则）:
    filterType=1 关键词检测 → KeywordRule 表 → keyword_filter/center_policy
    filterType=2 文件哈希检测 → Md5Rule 表      → md5_filter/center_policy
  固定逻辑（无策略表，检测逻辑内置）:
    filterType=3 电子文件密级标志 → security_classification_level_filter/inner_policy
    filterType=4 密级标志检测      → secret_level_detect/inner_policy
    filterType=5 其他检测(公文格式) → official_format_detect/inner_policy
  五条告警共用 Alert 表（靠 filterType 列区分），共用 SecretInfoAlert 结构体上报。
  上报触发: 每 10 分钟一次 OR 某个 filterType 的未上报告警 >= 500 条，先满足先触发。
-->

- **类型**: 常驻守护（文件扫描）+ 事件驱动（告警上报）
- **触发条件**:
  - **文件扫描**: 监控目录发现新文件/变更文件时立即检测
  - **告警上报**: 每 10 分钟定时触发 OR 某个 filterType 未上报数量 ≥ 500（先满足先触发）
- **输入**: 监控目录文件 + KeywordRule 表/Md5Rule 表中的活跃规则

- **处理逻辑**:
  ```
  步骤1: 文件扫描 → 遍历监控目录，对新文件/变更文件:
    跳过: 已处理文件(通过MD5去重)

  步骤2: 策略驱动检测(filterType=1 关键词):
    对每个文件:
    ├─ 加载 KeywordRule 表全部规则
    ├─ 检查文件类型(FilterFileType)和大小(FilterTypeSize)
    ├─ 逐行用 ruleContent(正则) 匹配文件内容
    ├─ 命中次数 ≥ minMatchCount → 生成 Alert(filterType=1)
    └─ Alert 写入 DB: status=0(未上报)

  步骤3: 策略驱动检测(filterType=2 文件哈希):
    对每个文件:
    ├─ 加载 Md5Rule 表全部规则
    ├─ 计算文件 MD5(ruleType=0) 或 SM3(ruleType=1)
    └─ 哈希值匹配 → 生成 Alert(filterType=2)

  步骤4: 固定逻辑检测(filterType=3 电子文件密级标志):
    ├─ 无对应策略表，检测逻辑内置在代码中
    ├─ 解析文件元数据中的密级标记字段(如 Word/PDF 属性中的密级)
    └─ 命中 → 生成 Alert(filterType=3)

  步骤5: 固定逻辑检测(filterType=4 密级标志):
    ├─ 无对应策略表
    ├─ 扫描文件内容中的密级水印/印章图像、密级文本标记
    └─ 命中 → 生成 Alert(filterType=4)

  步骤6: 固定逻辑检测(filterType=5 公文格式/其他):
    ├─ 无对应策略表
    ├─ 检查公文版式格式、电子文件格式合规性
    └─ 命中 → 生成 Alert(filterType=5)

  步骤7: 告警上报（双触发条件）:
    触发条件: 每 10 分钟 OR 某 filterType 未上报 ≥ 500 条
    ├─ 查询: SELECT filterType, COUNT(*) FROM Alert WHERE status=0 GROUP BY filterType
    ├─ 判断: time since lastFlush > 10min OR any filterType count >= 500
    ├─ 满足触发 → 按 filterType 分组上报告警:
    │
    │   filterType=1 → POST /V2/file_filter/keyword_filter/center_policy
    │   filterType=2 → POST /V2/file_filter/md5_filter/center_policy
    │   filterType=3 → POST /V2/file_filter/security_classification_level_filter/inner_policy
    │   filterType=4 → POST /V2/file_filter/secret_level_detect/inner_policy
    │   filterType=5 → POST /V2/file_filter/official_format_detect/inner_policy
    │
    │   每个请求体: SecretInfoAlert 结构体数组(见 api-secret-info-alert-report.md)
    │   请求头: Cookie, Content-Encoding: gzip
    │   成功 → Alert.status=1, Alert.reportedAt=now
    │   失败 → Alert.status=2, 指数退避重试(1m/5m/15m, 最多3次)
    └─ 更新 lastFlush 时间戳
  ```
- **输出**: Alert 表统一存储（filterType 区分类型）；分 5 个 API 上报
- **与 API 的交互**: 5 个接口（见 api-secret-info-alert-report.md）
- **索引建议**: `CREATE INDEX idx_alert_status_filtertype ON Alert(status, filterType)`

### 进程：状态采集与上报

- **类型**: 定时触发
- **触发条件**: 认证成功后，定时采集（默认300s）
- **输入**: 本机系统状态（CPU/内存/磁盘）
- **处理逻辑**:
  ```
  步骤1: 采集系统指标:
    ├─ 每个核心的 CPU 使用百分比: [{physicalId, cpuUsage}, ...]
    ├─ 内存使用率: 0-100
    └─ 磁盘可用空间: GB

  步骤2: 写入 StatusSnapshot 表: { time, mem, cpu(json), disk, did }

  步骤3: 上报 POST /V2/system_status
    ├─ 请求体: { mem, cpu: [{physicalId, cpuUsage}], disk, time, did }
    ├─ 请求头: Cookie, Accept-Encoding: gzip
    ├─ 成功 → StatusSnapshot.status=1, reportedAt=now
    └─ 失败 → 缓存，下次一起上报
  ```
- **输出**: StatusSnapshot 表；API 上报
- **与 API 的交互**: `POST /V2/system_status`

### 进程模板（可复用）

```markdown
### 进程：[进程名称]

- **类型**: [常驻守护 | 定时触发 | 事件驱动 | 组合]
- **触发条件**: [描述]
- **输入**: [数据来源]
- **处理逻辑**:
  ```
  步骤1: [描述]
  步骤2: [描述]
  ```
- **输出**: [产物]
- **异常处理**: [失败行为]
- **与 API 的交互**: [引用的 API]
```
