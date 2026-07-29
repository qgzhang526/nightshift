# 数据模型

<!--
  基于 api-*.md 和 flow-*.md 提取的数据实体定义。
  本项目为检测器（probe）→ 管理平台 的单向通信模型，无人类用户。
  认证方式：Cookie Session（Set-Cookie），无 API Key。
  通信协议：HTTPS + gzip 压缩，详见 communicate-protocol.md。
-->

## 实体：RegisterAuth（注册认证状态）

<!-- flow-register-auth.md 后置条件中引用 -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| deviceId | string | 否 | 否 | 管理平台分配的检测器 ID（注册成功后回填） |
| softVersion | string(32) | 是 | 否 | 软件版本号，格式 YYYYMMDD_XXXX |
| registerStatus | integer | 是 | 否 | 0=注册成功, 1=注册失败, 2=审核中。对应 API 响应的 type 字段 |
| registerMessage | string(64) | 否 | 否 | 管理平台返回的注册结果描述 |
| cookieSession | string | 否 | 否 | 认证成功后 Set-Cookie 返回的会话 ID |
| cookieExpiresAt | datetime | 否 | 否 | Cookie 过期时间 |
| lastHeartbeatAt | datetime | 否 | 否 | 最后一次心跳成功时间 |
| createdAt | datetime | 是 | 否 | 自动生成 |
| updatedAt | datetime | 是 | 否 | 自动更新 |

## 实体：KeywordRule（关键词策略规则）

<!-- api-command-policy-get.md module="keyword_filter" -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| ruleId | integer | 是 | 是 | 管理平台下发的规则 ID |
| ruleContent | string(512) | 是 | 否 | 正则表达式，agent 不解释含义，直接存储 |
| ruleDesc | string(128) | 否 | 否 | 规则描述 |
| minMatchCount | integer | 是 | 否 | 最小匹配次数，默认 1 |
| filterFileType | json | 否 | 否 | 可为 null。对照表：1=文档,2=图片,3=文本,4=压缩包,5=邮件 |
| filterMinSize | integer | 否 | 否 | 过滤最小文件大小（KB） |
| filterMaxSize | integer | 否 | 否 | 过滤最大文件大小（KB） |
| extendedFields | json | 否 | 否 | 任意 key-value，收到什么存什么 |
| cmd | string(10) | 是 | 否 | 下发时的操作类型：add/del/reset |
| version | string(64) | 是 | 否 | 策略版本号 |
| createdAt | datetime | 是 | 否 | 自动生成 |
| updatedAt | datetime | 是 | 否 | 自动更新 |

## 实体：Md5Rule（文件哈希策略规则）

<!-- api-command-policy-get.md module="md5_filter" -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| ruleId | integer | 是 | 是 | 管理平台下发的规则 ID |
| ruleType | integer | 是 | 否 | 对照表：0=MD5, 1=SM3 |
| ruleContent | string(128) | 是 | 否 | MD5 或 SM3 哈希值 |
| ruleDesc | string(128) | 否 | 否 | 规则描述 |
| extendedFields | json | 否 | 否 | 任意 key-value |
| cmd | string(10) | 是 | 否 | 下发时的操作类型：add/del/reset |
| version | string(64) | 是 | 否 | 策略版本号 |
| createdAt | datetime | 是 | 否 | 自动生成 |
| updatedAt | datetime | 是 | 否 | 自动更新 |

## 实体：CommandTask（指令任务）

<!-- api-command-policy-get.md type="command" + api-command-policy-report.md -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| cmd | string(128) | 是 | 否 | 指令名（sync_time 等） |
| cmdId | string(128) | 是 | 是 | 管理平台下发的指令 ID |
| param | json | 否 | 否 | 指令参数（sync_time 时为空） |
| status | integer | 是 | 否 | 0=待执行, 1=执行成功, 2=执行失败, 3=超时 |
| resultMessage | string(128) | 否 | 否 | 执行结果描述 |
| resultDetail | json | 否 | 否 | 执行详情（字符串数组） |
| executedAt | datetime | 否 | 否 | 执行完成时间 |
| reportedAt | datetime | 否 | 否 | 上报到管理平台的时间 |
| createdAt | datetime | 是 | 否 | 接收时间 |

## 实体：Alert（告警记录）

<!-- api-secret-info-alert-report.md -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| alertId | integer | 是 | 是 | 告警 ID（自增） |
| time | datetime | 是 | 否 | 告警时间 |
| ruleId | integer | 是 | 否 | 触发的规则 ID |
| ruleDesc | string(128) | 否 | 否 | 规则描述 |
| filterType | integer | 是 | 否 | 对照表：1=关键词检测, 2=文件MD5检测, 3=电子文件密级标志, 4=密级标志, 5=其他 |
| fileSummary | string(1024) | 否 | 否 | 可为 null，告警文件摘要 |
| fileMd5 | string(64) | 是 | 否 | 文件 MD5 |
| fileInpath | string(512) | 否 | 否 | 可为 null，文件路径 |
| fileName | string(128) | 是 | 否 | 文件名 |
| fileSize | integer | 是 | 否 | 文件大小（KB） |
| fileType | string(32) | 是 | 否 | 大写字母，不含点，如 DOC |
| transmitTime | datetime | 是 | 否 | 文件传播时间 |
| fileDesc | string(512) | 否 | 否 | 可为 null，命中关键词上下文 |
| fileSource | string(256) | 否 | 否 | 文件来源（URL/账号） |
| sip | string(45) | 是 | 否 | 源 IP（IPv4 或 IPv6） |
| sport | integer | 是 | 否 | 源端口 |
| smac | string(18) | 是 | 否 | 源 MAC |
| dip | string(45) | 是 | 否 | 目的 IP |
| dport | integer | 是 | 否 | 目的端口 |
| dmac | string(18) | 是 | 否 | 目的 MAC |
| fileDirection | integer | 是 | 否 | 1=发送, 2=接收, 3=未知 |
| sender | string(128) | 否 | 否 | 发送者 |
| receiver | string(256) | 否 | 否 | 接收者，多个用 ; 分隔 |
| appProtocol | string(32) | 否 | 否 | 应用协议（HTTP/SMTP/POP3） |
| appName | string(128) | 否 | 否 | 软件名 |
| payloadType | integer | 是 | 否 | 1=Web, 2=DNS, 3=Email, 4=Netdisk, 5=Filetransfer, 6=IM, 99=Other |
| payloadDetail | json | 否 | 否 | 鉴别对象，结构由 payloadType 决定 |
| extendFields | json | 否 | 否 | 扩展字段 |
| status | integer | 是 | 否 | 0=未上报, 1=已上报, 2=上报失败 |
| reportedAt | datetime | 否 | 否 | 上报到管理平台的时间 |
| createdAt | datetime | 是 | 否 | 自动生成 |

## 实体：StatusSnapshot（系统状态快照）

<!-- api-status-report.md POST /V2/system_status -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| time | datetime | 是 | 否 | 采集时间 |
| did | string(64) | 否 | 否 | 多服务器时标识服务器编号 |
| memUsage | integer | 是 | 否 | 内存使用率 (0-100) |
| diskAvailable | integer | 是 | 否 | 磁盘可用空间（GB） |
| cpuData | json | 是 | 否 | CPU 信息数组 [{physicalId, cpuUsage}, ...] |
| status | integer | 是 | 否 | 0=未上报, 1=已上报 |
| reportedAt | datetime | 否 | 否 | 上报到管理平台的时间 |
| createdAt | datetime | 是 | 否 | 自动生成 |

## 实体：PolicyReport（策略生效状态上报缓存）

<!-- api-command-policy-report.md POST /V2/sys_manager/report_policy -->

| 字段 | 类型 | 必填 | 唯一 | 说明 |
|------|------|------|------|------|
| id | string (UUID) | 是 | 是 | 主键 |
| time | datetime | 是 | 否 | 状态采集时间 |
| cmdId | string(128) | 是 | 否 | 管理平台下发的指令 ID |
| policyStatus | json | 是 | 否 | 策略生效状态，map 数组 |
| status | integer | 是 | 否 | 0=未上报, 1=已上报 |
| reportedAt | datetime | 否 | 否 | 上报时间 |
| createdAt | datetime | 是 | 否 | 自动生成 |

## 实体关系

```
RegisterAuth 1 ──── 0..1 Cookie Session   (注册成功后建立会话)
CommandTask 自包含                          (不关联其他实体)
KeywordRule 自包含                           (独立存储，按 version+cmd 管理)
Md5Rule 自包含                                (独立存储，按 version+cmd 管理)
Alert 关联 KeywordRule/Md5Rule                (通过 ruleId 和 filterType 区分)
StatusSnapshot 自包含                          (独立采集)
PolicyReport 自包含                            (独立上报缓存)
```

<!--
  说明：
  - 本项目无 User 实体（无人类用户）
  - 请求头中的 User-Agent 格式为 device_id/soft_version(vendor_name)，其中 device_id
    来自配置，不存表
  - 注册请求体中的 iface/cpu/disk/contact 字段是硬件和单位信息，仅用于传输，
    不在本地持久化存储
  - api-status-report.md 的 POST /V2/business_status 接口请求体尚未填充，
    暂不定义对应实体
  - api-externded-report.md 的 POST /V2/externded/data 接口请求体尚未填充，
    暂不定义对应实体
-->
