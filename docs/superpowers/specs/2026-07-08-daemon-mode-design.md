# Nightshift Daemon 模式设计

> 日期：2026-07-08 | 状态：设计完成，待评审

---

## 一、背景与目标

### 现状

Nightshift 当前是 cron 定时驱动的自主开发框架。opencode 在固定时间窗口（夜间/午休）运行，时间到期后停止，第二天从零开始。

### 目标

新增 **Daemon 模式**，支持 7x24 持续运行、持续迭代、人工 CLI 指令启停和纠偏。

### 核心原则

- **不引入新语言/新二进制**：只新增 bash 脚本，复用现有机制
- **不破坏 cron 模式**：cron 和 daemon 两种模式共存，各有适用场景
- **不阻断自主工作**：agent 遇到模糊需求时不等待人工确认，而是做假设、记录决策、继续干活

---

## 二、执行模式总览

```
功能维度：
  Greenfield（0 代码构建）        — 已有
  Brownfield（已有项目构建）       — 已有

执行维度：
  cron 定时          →  nightly.sh <project> <minutes>            — 已有
  手动单次            →  nightly.sh <project> <minutes>            — 已有
  全时 daemon        →  nightshift daemon start <project> [opts]  — 本次新增
```

---

## 三、架构：文件消息通道

在项目现有文件交互模式上扩展，不引入网络依赖。

```
CLI 脚本          Daemon 脚本           opencode (agent)
    │                  │                      │
    │  写命令 JSON      │                      │
    ├─────────────────→│                      │
    │                  │  调 opencode run     │
    │                  ├─────────────────────→│
    │                  │                      │ 读 NIGHTSHIFT.md
    │                  │                      │ 读 specs/
    │                  │                      │ 读 git log
    │                  │                      │ 读 decisions/
    │                  │                      │ 读 commands/
    │                  │                      │ 执行一个任务
    │                  │                      │ 写 decisions/ 决策日志
    │                  │                      │ commit + 更新 status
    │                  │                      │
    │                  │    opencode 退出     │
    │                  │←─────────────────────┤
    │                  │                      │
    │                  │  读 status.json      │
    │  读 status.json  │                      │
    │←─────────────────┤                      │
```

---

## 四、项目目录新增结构

```
/data/projects/<project>/.nightshift/
├── commands/                     # CLI 写入命令
│   └── cmd-<timestamp>.json
├── commands/processed/           # agent 处理后的命令归档
├── decisions/                    # agent 的决策日志
│   └── dec-<timestamp>.json
├── daemon.lock                   # daemon 进程锁（复用 flock）
├── session.lock                  # cron 会话锁（已有，与 daemon 共用）
├── status.json                   # daemon 运行状态
├── daemon.log                    # daemon 自身日志
├── prompts/                      # 已有
├── config                        # 已有（新增配置项）
└── ...
```

---

## 五、文件 IPC 协议

### 5.1 命令文件（CLI → Daemon）

CLI 写入 `.nightshift/commands/cmd-<timestamp>.json`：

```json
{ "command": "start",  "timestamp": "ISO8601" }
{ "command": "stop",   "timestamp": "ISO8601" }
{ "command": "pause",  "timestamp": "ISO8601" }
{ "command": "resume", "timestamp": "ISO8601" }
{
  "command": "adjust",
  "timestamp": "ISO8601",
  "message": "人工指令内容"
}
```

### 5.2 状态文件（Daemon → CLI）

`.nightshift/status.json`，daemon 每步更新：

```json
{
  "project": "my-system",
  "state": "running",
  "daemon_pid": 12345,
  "mode": "active",
  "time_budget_minutes": null,
  "current_task": {
    "name": "实现用户注册 POST /api/auth/register",
    "step": "writing tests"
  },
  "session": {
    "id": "ns-daemon-20260707-120000",
    "branch": "ns-daemon-20260707-120000",
    "started": "2026-07-07T12:00:00Z",
    "elapsed_minutes": 135
  },
  "progress": {
    "tasks_completed": 3,
    "tasks_total": 12,
    "tasks_since_last_quality": 3,
    "quality_checks_passed": 1,
    "errors": 0
  },
  "sub_agents_active": 0,
  "last_error": null,
  "last_updated": "2026-07-07T14:15:30Z"
}
```

state 枚举：`idle | running | paused | stopping`

state 持久化：**state 写入 status.json 而非仅内存变量。** daemon 启动时先读 status.json，如果上次以 paused 状态退出（如机器重启），则以 paused 状态恢复，等待 resume 命令。

### 5.3 决策日志（Agent → 追溯）

`.nightshift/decisions/dec-<timestamp>.json`：

```json
{
  "id": "dec-20260707-153000",
  "type": "spec_assumption",
  "summary": "权限模型：假定使用 API Key 鉴权",
  "detail": "permissions.md 缺失。根据 api-*.md 中无 role 检查的现状，假设为 API Key + session 模式。如需要 RBAC，请补充 permissions.md。",
  "timestamp": "2026-07-07T15:30:00Z",
  "files_affected": ["internal/middleware/auth.go"]
}
```

type 枚举：`spec_assumption | design_choice | todo_decompose | error`
- `error` 类型：由 daemon 脚本在 opencode 连续两次调用失败时自动写入，记录错误原因。

decisions 是**纯决策日志，只读、只追溯**，不影响 agent 行为。agent 永远不等人工确认。

---

## 六、CLI 命令

```bash
# === 生命周期 ===
nightshift daemon start <dir>                          # 无限时，active 模式
nightshift daemon start <dir> --mode idle              # idle 模式
nightshift daemon start <dir> --budget 480m            # 限时
nightshift daemon stop <dir>                           # 优雅停止
nightshift daemon pause <dir>                          # 暂停
nightshift daemon resume <dir>                         # 恢复

# === 干预 ===
nightshift adjust <dir> "消息"                          # 调整方向

# === 查看 ===
nightshift status <dir>                                 # 查看状态
nightshift status <dir> --watch                         # 持续刷新
nightshift decisions <dir>                              # 决策日志列表
nightshift decisions <dir> --last 10                    # 最近 N 条
```

### 实现原则

- CLI 是纯 bash 脚本，一个 case 分支 3-5 行
- 所有命令的核心操作是往 `commands/` 写一个 JSON 文件
- `start` 特殊：检查 daemon 是否存活 → 后台启动 `nightshift-daemon` 进程
- `status` 直接读 `status.json`
- **CLI 发 stop/pause 等命令前需检查 daemon 是否存活**，不存活则提示而非写文件

---

## 七、Daemon 模式参数

| 参数 | 效果 |
|------|------|
| `--mode active`（默认） | 当前阶段完成后，自动从总体目标拆解下一批任务继续 |
| `--mode idle` | 当前阶段完成后进入 idle 状态，等人工设新目标 |
| `--budget Nm` | 限时模式，N 分钟后自动进入停止流程 |
| 不设 --budget | 无限时，一直跑直到人工 stop |

---

## 八、Daemon 脚本逻辑（`nightshift-daemon`）

### 8.1 整体定位

`nightshift-daemon` 是薄壳 bash 脚本。它**不写代码、不拆解任务、不做质量检查**——这些全由 opencode 完成。daemon 只做三件事：**管理循环、检查命令、调用 opencode**。

### 8.2 启动阶段

```
1. 复用 nightly.sh 预检逻辑（opencode/git 可用、依赖、构建验证）
2. 读取 NIGHTSHIFT.md，获取模式配置（--mode 参数优先）
3. 读取 status.json：如果上次 state 是 paused，以 paused 启动
4. 获取 daemon 锁（daemon.lock，flock）
5. 写 status.json 初始状态（state: running）
6. 进入主循环
```

### 8.3 主循环

```
while true:
  A. 扫描 .nightshift/commands/
     - stop   → state=stopping
     - pause  → state=paused，写 status.json
     - resume → state=running，写 status.json
     - adjust → 追加到 NIGHTSHIFT.md「当前阶段」
     - 处理完的命令移到 commands/processed/
     - 文件按时间戳排序处理

  B. 状态判断
     state=paused    → sleep 30s, continue
     state=idle      → sleep 60s, continue
     state=stopping  → 等 opencode 结束时退出循环

  C. 时间预算检查（如果 --budget 已设）
     budget 剩余 < 30min → 设置环境变量 STOP_NEW_TASKS=1
     budget 到期          → state=stopping, continue

  D. 调用 opencode
     opencode run "$DAEMON_PROMPT" --dir <project> [--model <model>]
     失败（exit ≠ 0）→ 重试一次
     仍失败 → 写 decisions/ + 标记任务为 [失败]，continue

  E. opencode 退出后
     更新 status.json
     读 NIGHTSHIFT.md，判断待办状态
     如果所有待办完成 + mode=idle → state=idle
     continue
```

### 8.4 收尾阶段（stop 触发）

```
1. 不立即杀 opencode，等当前调用正常结束
2. 无未提交改动 → 合并 ns-daemon-xxx 分支到 main
3. 有未提交改动 → stash
4. 合并成功后删分支、打 tag
5. 写最终 status（state=idle）
6. 释放锁，退出
```

### 8.5 与 cron 的锁关系

**cron 和 daemon 共用 `.nightshift/session.lock`（flock），互斥。** 同一时间只有一个进程能操作项目。

**注意事项（需写入文档）：**
- daemon paused 时持有锁，cron 定时任务无法执行
- 如需夜间 cron 自动运行，应在上一个 `nightshift daemon stop` 结束 daemon
- 如需 daemon 长期运行，应关闭该项目对应的 cron 任务
- 两者共存但不同时运行，使用时明确选择其一

---

## 九、会话分支策略

### cron 模式（不变）
每次会话一个分支 `nightshift/YYYY-MM-DD-HHMM`，结束后合并。

### daemon 模式
**一个 daemon 生命周期一条长分支。**

```
daemon start → 创建分支 ns-daemon-20260707-120000
  → opencode 调 1: commit A → 仍在 ns-daemon-xxx 分支上
  → opencode 调 2: commit B → 仍在 ns-daemon-xxx 分支上
  → ...
daemon stop  → 合并到 main → 删分支 → 打 tag
```

不在 main 上直接干活：如果 daemon 跑了两天中间出问题，整段可以 `git reset --hard ns-daemon-xxx` 回滚。

---

## 十、任务粒度

### daemon 模式硬约束

**一个任务 = 一次 opencode 调用 = 一个 commit。**

```
✅ "实现 POST /api/auth/register 端点"     ← 单个端点
✅ "给 User 模型添加 avatar_url 字段"       ← 单表改动
✅ "修复登录接口空密码导致 panic 的 bug"     ← 单 bug
❌ "实现用户模块（注册+登录+信息修改）"       ← 太粗，应在拆解阶段拆开
❌ "重构 internal/handler 目录"              ← 太粗
```

### cron 模式
不强约束，但 prompt 建议："优先拆到单端点/单函数粒度，方便中断恢复。"

---

## 十一、Git Log 使用策略

### cron 模式（不变）
```bash
git log --oneline -20
```

### daemon 模式
不再看固定行数。看本 daemon 会话分支从起点的全部记录：

```bash
git log ns-daemon-{id}~1..HEAD --oneline
```

如果超过 50 个 commit，截断为最近 50 个。保证每轮 opencode 看到本生命周期内的全部变更。

---

## 十二、Commit Message 格式（daemon 模式强制要求）

每轮 opencode 重启时依赖 git log 理解"刚才做了什么"，因此 commit message 必须详细。

```markdown
<type>: <concise summary>

- Decision: <what choice was made and why>
- Files: <files created/modified>
- Next: <what should happen next with this code>
```

### 合格示例

```
feat: add POST /api/auth/register endpoint

- Decision: JWT auth with 24h expiry (assumed API Key mode since permissions.md 
  not yet written; recorded in decisions/dec-20260707-120000.json)
- Files: internal/handler/register.go (+), internal/middleware/auth.go (+)
- Next: write tests for edge cases (empty body, duplicate username)
```

### 不合格示例

```
"fix: fix bug"           ← 下轮无法理解改了什么
"feat: add stuff"        ← 无法接上
"wip"                    ← 无意义
```

### cron 模式
保持现有要求，不强约束此格式。

---

## 十三、质量检查触发

### cron 模式（不变）
时间预算进度 ≥ 70% 触发。

### daemon 模式
**每 N 个任务触发一次 + stop 时必触发。**

- 默认 `QUALITY_INTERVAL=5`（每完成 5 个任务触发一次全量测试+构建+lint+审查）
- 可在 `.nightshift/config` 中配置
- daemon 通过 `status.json` 的 `tasks_since_last_quality` 计数器跟踪
- 每完成一个任务计数器 +1，达到阈值触发质量检查后归零
- 收到 stop 命令 → 最后一次质量检查后再合并

不每轮都跑——每次 opencode 调用仅 5-10 分钟，全量测试开销太大。

---

## 十四、日报生成策略

### cron 模式（不变）
每次会话生成一份 `reports/YYYY-MM-DD-HHMM.md`。

### daemon 模式
**daemon stop 时出一份总报告。** 中间过程由 decisions 日志 + git log 覆盖追溯。报告覆盖整个 daemon 生命周期：
- 完成了多少任务
- 做了多少决策
- 质量检查结果
- 遗留问题

---

## 十五、崩溃恢复

opencode 某次调用失败的处理流程：

```
opencode 调 N 次: 执行任务 → 失败退出 (exit ≠ 0)
  → daemon 重试同一任务一次
  → 仍失败 → 写 decisions/ 记录失败原因
  → 在 NIGHTSHIFT.md 中标记该任务 [失败]
  → 跳过，进入下一轮循环做下一个任务
```

**不停止 daemon。** 一个任务崩溃不应阻断整个 7x24 流程。

---

## 十六、人工纠偏流程

方向性调整不改 spec，而是通过 CLI 把指令写入 NIGHTSHIFT.md：

```
你: nightshift adjust my-project "优先日志模块，策略引擎先放一放"
    → CLI 写 commands/ 文件
    → daemon 读到 → 追加到 NIGHTSHIFT.md「当前阶段」
    → 下一轮 opencode 读到新优先级 → 任务重排 → 按新方向执行
```

规格调整直接编辑 spec 文件：
```
你: vi specs/api-user.md （改了某个字段）
    → 当前轮 opencode 正在跑（看不到）
    → opencode 退出，daemon 再调下一轮
    → 下一轮 opencode 启动 → git diff 检测到 specs/ 变更 → 带入适配
```

**几秒到几分钟生效。**

---

## 十七、新增文件清单

### 框架目录（`/opt/nightshift/`）

| 文件 | 类型 | 行数估算 | 说明 |
|------|------|---------|------|
| `nightshift` | 新建 | ~80 | CLI 脚本 |
| `nightshift-daemon` | 新建 | ~150 | Daemon 循环脚本 |
| `prompts/main-session.md` | 修改 | +50 | 新增 DAEMON MODE 章节 |
| `prompts/code-review-agent.md` | 不改 | - | cron/daemon 共用 |
| `nightly.sh` | 不改 | - | cron 模式保留不动 |

### 项目目录（`/data/projects/<project>/.nightshift/`）

| 路径 | 类型 | 说明 |
|------|------|------|
| `commands/` | 新建 | CLI 命令队列 |
| `commands/processed/` | 新建 | 已处理命令归档 |
| `decisions/` | 新建 | Agent 决策日志 |
| `daemon.lock` | 自动 | Daemon 进程锁 |
| `status.json` | 自动 | Daemon 运行状态 |
| `config` | 修改 | 新增 QUALITY_INTERVAL、MAX_PARALLEL_SUBAGENTS |

### `.nightshift/config` 新增配置项

```
# Daemon 模式配置
DAEMON_DEFAULT_MODE=active       # active 或 idle
QUALITY_INTERVAL=5               # 每 N 个任务触发全量质量检查
MAX_PARALLEL_SUBAGENTS=1         # 子 agent 最大并发数（默认串行）
```

---

## 十八、与 Cron 模式的对比

| | Cron 模式 | Daemon 模式 |
|---|---|---|
| **触发** | crontab 定时 | CLI 手动 start |
| **运行方式** | 一次调用，连续跑几小时 | 反复调用，每次做一个任务 |
| **上下文** | 持续积累，有连贯记忆 | 每轮重启，靠文件传记忆 |
| **分支** | 每次会话一个短分支 | 整个 daemon 生命周期一个长分支 |
| **日报** | 每次会话一份 | daemon stop 时一份总报告 |
| **质量检查** | 时间预算 ≥ 70% | 每 N 个任务 + stop 时 |
| **任务粒度** | 建议细粒度 | 强制单端点/单函数粒度 |
| **commit 格式** | 标准格式 | 强制 Decision/Files/Next 三字段 |
| **git log** | --oneline -20 | 本 daemon 分支全量 |
| **人工介入** | 改文件等下一轮（数小时） | CLI adjust，几分钟生效 |
| **适用场景** | 夜间无人值守大块开发 | 白天需频繁纠偏的持续迭代 |

**两者互补，非互斥。不应二选一。** cron 和 daemon 共用同一把 flock 锁，同一时间只有一个在跑。

---

## 十九、否决项

以下方向已讨论并否决，记录原因避免反复：

| 提议 | 否决原因 |
|------|---------|
| Go daemon 二进制 | 引入新语言，工程过重。bash 脚本足够 |
| 审核队列阻塞等待 | 违背 7x24 自主工作初衷 |
| 轻量上下文摘要 | 精度风险大于 token 节省，当前 3-5k token/轮可接受 |
| DAEMON_PROMPT 来自 cron prompt | 两个模式 token 开销差异不大，共用 prompt 避免维护两份 |
| Pause 时释放锁 | 使用模式冲突：两者同时跑在操作上不安全，用户应明确选其一 |
| approve/reject 命令 | 审核队列概念已废弃，改为不阻塞的 decisions 日志 |

---

## 二十、子 Agent 串行化

- 默认 `MAX_PARALLEL_SUBAGENTS=1`，子 agent 严格串行
- 主 agent 本身就是单任务串行执行（一次 opencode 调用一个任务）
- 只有代码审查阶段才派发子 agent（最多 1 个）
- 考虑内网模型并发量，串行不会给模型服务造成压力

---

## 二十一、Token 开销分析

daemon 模式每轮 opencode 调用的固定开销：

| 每轮必读 | 估算 |
|---------|------|
| NIGHTSHIFT.md | ~2-3k tokens |
| 当前任务相关 1-2 个 spec 文件 | ~1-2k tokens |
| git log（本 daemon 分支） | ~几百 tokens |
| commands/ 扫描 | ~忽略 |
| DAEMON MODE prompt 章节 | ~1.5k tokens |
| **合计** | **~5-7k tokens** |

复用现有 spec 分批读策略，不引入摘要层。此开销属于可接受范围。

---

## 二十二、Prompt 层改动（`main-session.md` 新增章节）

在现有 WORKFLOW 章节后追加 DAEMON MODE 章节，核心内容：

- 核心循环（读取 NIGHTSHIFT.md → 做一个任务 → 退出；不做命令处理，命令由 daemon 脚本在调 opencode 前处理完毕）
- NIGHTSHIFT.md 中的 adjust 条目标识（daemon 已把人工指令追加到"当前阶段"，opencode 读到时应据此调整任务优先级）
- 待办为空时的行为（mode=active → 拆解"总体目标"为新任务 → 写入待办清单；mode=idle → 标记当前阶段完成，退出）
- 待办不为空时：选一个任务 → TDD 实现 → commit → 退出（daemon 会立即再次调用做下一个）
- 任务粒度硬约束：一个端点/一个函数/一个 bugfix，不允许多模块合并
- 决策日志写入规范（遇到 spec 缺失 → 起草 → 写 decisions/ 记录假设 → 不等确认 → 继续）
- 质量检查触发（daemon 设置 QUALITY_DUE 环境变量时，opencode 本轮不做新任务，执行全量测试+构建+lint+审查）
- Commit 格式强制要求（Decision / Files / Next 三字段，每轮重启依赖 git log 理解状态）
- Git log 查看策略：`git log <daemon-branch>~1..HEAD --oneline`（本生命周期全量，超过 50 截断）
- 人工 spec 变更检测（`git diff` 检测 `specs/` 变更，如有变更优先适配后再执行任务）
- 列表项数较少且独立时不派发子 agent；如需子 agent，最多 1 个串行
- NIGHTSHIFT.md「上次中断点」每任务更新（与 cron 模式一致）
- 任务失败重试一次，仍失败则写 decisions/ 记录、标记 [失败]、跳过

---

## 二十三、spec 起草与人工修改

agent 起草的 spec 和人工写的 spec 地位平等。一旦 agent 写入 `specs/`，它就是规范源：

| 你要改什么 | 怎么做 | agent 怎么感知 |
|-----------|--------|---------------|
| API 的某个字段定义不对 | 直接编辑 `specs/api-xxx.md` | 下一轮 opencode `git diff` 检测到变更 |
| 任务的优先级顺序不对 | `nightshift adjust "先做XX"` | 下轮读到 NIGHTSHIFT.md 当前阶段 |
| agent 整体方向跑偏 | `nightshift adjust "..."` | 同上方向调整写 `NIGHTSHIFT.md`，规格调整直接改 spec 文件。agent 本身 **只读不改 specs**，由 daemon 的 opencode 调用检测到变更后适配。 |
