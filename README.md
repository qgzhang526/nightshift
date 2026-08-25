# Nightshift：opencode 闲时自主开发系统

## 概述

Nightshift 是一套让 opencode 在闲时（夜间 / 午休 / 周末）自主推进项目开发的框架。

你只需要写好规范文档，配置定时任务，每天早起看报告即可。opencode 会自己拆解任务、写代码、跑测试、构建验证、自审查、出日报，遇到需要决策的问题写在日报里等你拍板。

---

## 快速开始

### 1. 部署框架

```bash
# 将 nightshift/ 目录放到内网服务器上
scp -r nightshift/ user@server:/opt/
ssh user@server
chmod +x /opt/nightshift/*.sh
```

### 2. 创建项目

```bash
# 初始化新项目
/opt/nightshift/init-project.sh /data/projects/my-system

# 进入项目，编辑规范文档
cd /data/projects/my-system
```

### 3. 配置项目

```bash
# 1) 编辑 NIGHTSHIFT.md — 填入项目目标和技术栈
vi NIGHTSHIFT.md

# 2) 编辑 specs/ — 填入 API、模型、权限等规范
vi specs/models.md
vi specs/api-*.md

# 3) 编辑 opencode.jsonc — 配置 AI 提供商（如使用内网模型）
vi opencode.jsonc

# 4) 编辑 .nightshift/config — 配置通知 webhook（可选）
vi .nightshift/config

# 5) 配置环境变量
cp .env.example .env
vi .env  # 填入数据库连接串、密钥等
```

### 4. 编写规范文档

`specs/` 目录下已有模板文件，按以下顺序填写：

| 文件 | 写什么 | 优先级 |
|------|--------|--------|
| `NIGHTSHIFT.md` | 项目一句话目标 + 技术栈确认 | 第一步 |
| `models.md` | 所有实体、字段、类型、约束、关系 | 必填 |
| `api-*.md` | 每个模块的接口（参照 `api-example.md` 格式） | 必填 |
| `rules.md` | 策略 DSL + 内部后台业务流程（文件监控/定时任务等） | 有策略需求或后台进程则填 |
| `permissions.md` | 认证和鉴权方式（API Key / RBAC / 无需认证） | 有外部调用则填 |
| `flow-*.md` | 跨接口的业务流程（参照 `flow-example.md` 格式） | 有联动则填 |
| `constraints.md` | 非功能约束：加密、性能、合规 | 有则填 |
| `pages.md` | 前端每个页面的路由、组件、状态 | 无前端则标注"无前端页面" |
| `mock-platform.md` | Mock 管理平台，开发阶段陪测用 | 无真实管理平台时必填 |

**编写原则：**

- 能写成表格的写成表格（LLM 解析准确率最高）
- 字段/类型/约束必须明确，不要留 "待定"
- `api-*.md` 一个模块一个文件，按 `api-example.md` 格式
- `flow-*.md` 一个场景一个文件，步骤间明确标注数据从哪步来

### 5. 配置定时任务

```bash
crontab -e

# 每晚 22:00 启动，8 小时窗口
0 22 * * * /opt/nightshift/nightly.sh /data/projects/my-system 480 >> /var/log/nightshift.log 2>&1

# 午休时段 2 小时窗口（可选）
0 12 * * * /opt/nightshift/nightly.sh /data/projects/my-system 120 >> /var/log/nightshift.log 2>&1
```

`nightly.sh` 参数：`<项目路径> [分钟数] [模型名]`

### 6. 手动试跑一次（验证配置）

```bash
# 30 分钟短窗口试跑，确认能正常启动
/opt/nightshift/nightly.sh /data/projects/my-system 30
```

### 7. Daemon 模式（7x24 持续执行，可选）

Daemon 模式让 opencode 持续工作，人工通过 CLI 随时启停和纠偏。

```bash
# 启动 daemon（无限时，active 模式）
/opt/nightshift/nightshift daemon start /data/projects/my-system

# 启动 daemon（限时 8 小时，idle 模式）
/opt/nightshift/nightshift daemon start /data/projects/my-system --budget 480m --mode idle

# 查看状态
/opt/nightshift/nightshift status /data/projects/my-system
/opt/nightshift/nightshift status /data/projects/my-system --watch  # 持续刷新

# 暂停 / 恢复
/opt/nightshift/nightshift daemon pause /data/projects/my-system
/opt/nightshift/nightshift daemon resume /data/projects/my-system

# 停止（完成当前任务后优雅退出）
/opt/nightshift/nightshift daemon stop /data/projects/my-system

# 实时调整方向
/opt/nightshift/nightshift adjust /data/projects/my-system "优先做日志模块"

# 查看 agent 决策日志
/opt/nightshift/nightshift decisions /data/projects/my-system --last 10
```

**模式参数说明：**

| 参数 | 效果 |
|------|------|
| `--mode active`（默认） | 当前阶段完成后自动拆解下一批任务 |
| `--mode idle` | 当前阶段完成后进入等待 |
| `--budget Nm` | N 分钟后自动停止 |
| 不设 --budget | 无限时，直到人工 stop |

**方向调整 vs 规格调整：**

- 改任务优先级/方向 → `nightshift adjust`
- 改具体 spec 内容 → 直接编辑 `specs/` 文件
- Agent 下一轮自动检测变更并适配（几秒到几分钟内生效）

**注意事项：**
- Daemon 和 cron 共用一个 flock 锁，同一项目两者不能同时运行
- Daemon paused 时持有锁，cron 无法执行 —— 需要通过 stop 释放
- 如需夜间 cron 自动运行，应在下班前 `nightshift daemon stop`

### 8. Monorepo 模式（基座 + 衍生，可选）

当一个基座项目需要派生出功能相似但模块有差异的新项目时，使用 Monorepo 模式统一管理。

#### 目录约定

```
my-platform/
├─ cmd/
│  ├─ base-app/main.go      ← 基座入口
│  └─ derived-app/main.go   ← 衍生入口
├─ internal/
│  ├─ common/               ← [共享] 两个 app 复用的核心逻辑
│  ├─ base-app/             ← [基座独有]
│  └─ derived-app/          ← [衍生独有]
├─ specs/
│  ├─ common/               ← 共享 spec
│  ├─ base-app/             ← 基座 spec
│  └─ derived-app/          ← 衍生 spec
└─ NIGHTSHIFT.md            ← 含「项目结构」和「模块归属」section
```

#### 从已有项目创建 Monorepo

```bash
# 将已有单应用项目迁移为 Monorepo 基座
/opt/nightshift/init-project.sh /data/projects/my-platform \
    --migrate-from /data/projects/base-app
```

迁移后原 `cmd/server/` → `cmd/base-app/`，`internal/` → `internal/base-app/`，自动生成 NIGHTSHIFT.md 的「项目结构」和「模块归属」。

#### 衍生新应用

```bash
# 在 Monorepo 中创建衍生应用
/opt/nightshift/nightshift project derive /data/projects/my-platform \
    --app derived-app --from base-app
```

自动创建目录结构，更新 NIGHTSHIFT.md 的元数据，追加待办清单初始化任务。

#### Agent 如何区分共享 vs 独有

NIGHTSHIFT.md 的「模块归属」表：

```markdown
| 路径 | 归属 | 影响范围 |
|------|------|----------|
| internal/common/ | 共享 | base-app + derived-app |
| internal/base-app/ | base-app | base-app |
| internal/derived-app/ | derived-app | derived-app |
```

Agent 修改文件时根据此表决定测试范围：
- 改了 `internal/common/` → 跑所有 app 的测试
- 改了 `internal/base-app/` → 只跑 base-app 测试

#### 构建

```bash
go build ./cmd/base-app/     # 构建单个
go build ./cmd/...           # 构建全部
```

---

## 日常工作流

### 你的日常

```
周一早上 9:00
  │
  ├─ 查看 reports/ 下的最新日报
  │   ├─ "完成的工作" → 了解进度
  │   ├─ "质量检查结果" → 确认构建/测试/审查通过
  │   ├─ "数据库变更" → 了解 migration 情况
  │   └─ "需人类决策" → 回复/补充 NIGHTSHIFT.md
  │
  ├─ 如需纠偏 → 编辑 NIGHTSHIFT.md「总体目标」或「特殊约束」
  │
  ├─ 如需补充功能 → 更新 specs/ 下的规范文件
  │  （opencode 下轮会自动检测 specs 变更并调整代码）
  │
  └─ 下一个闲时窗口 → opencode 自动继续推进
```

### opencode 的夜间日常

```
22:00 调度触发
  │
  ├─ 预检
  │   ├─ 检测 opencode/git 可用性
  │   ├─ 检测依赖是否安装（npm install / go mod download）
  │   ├─ 检测数据库连通性（如配置了 DATABASE_URL）
  │   └─ 创建 rollback tag
  │
  ├─ 崩溃恢复
  │   ├─ 检测未提交改动 → 自动 stash
  │   └─ 检测遗留 nightshift/* 分支 → 报告
  │
  ├─ 创建会话分支 nightshift/YYYY-MM-DD-HHMM
  │
  ├─ 启动序列
  │   ├─ 读取 NIGHTSHIFT.md → 了解目标和进度
   │   ├─ 读取 specs/ 全部文件 → 理解接口/模型/规则/约束
  │   ├─ 检测技术栈 → 确定 build/test/lint 命令
  │   ├─ 验证项目可构建 → 构建失败则先修复
  │   ├─ 校验 spec 一致性 → 跨文件引用检查
  │   └─ 检测 spec 变更 → 如有变更优先适配
  │
  ├─ 任务执行（70% 时间）
  │   ├─ 如果待办为空 → 拆解目标为子任务
  │   ├─ 选下一个就绪任务 → 更新「上次中断点」
  │   ├─ TDD 实现 → 测试通过 → 构建通过 → git commit
  │   │   └─ 有独立任务 → 派发子 agent 并行推进
  │   └─ 清空「上次中断点」→ 继续下一个任务
  │
  ├─ 质量迭代（20% 时间）
  │   ├─ 跑全量测试 → 失败则修复
  │   ├─ 构建验证 → 编译/打包无错误
  │   ├─ lint + typecheck → 报错则修复
  │   ├─ 派发代码审查子 agent → 严重问题修复
  │   └─ 补充遗漏测试
  │
  ├─ 收尾（10% 时间）
  │   ├─ 生成 reports/YYYY-MM-DD-HHMM.md
  │   ├─ 更新 NIGHTSHIFT.md 进度
  │   ├─ 合并会话分支到 main
  │   └─ 打 tag nightshift-YYYY-MM-DD-HHMM
  │
  └─ 通知 → webhook 推送结果
```

---

## 规范文档编写示例

下面以 "日志接收与策略处理上报系统" 为例，展示核心文件的写法。

### NIGHTSHIFT.md

```markdown
# 项目：日志接收与策略处理上报系统

## 总体目标
构建一个接收日志、按策略处理、上报结果的系统。纯后端服务，通过 API 提供所有功能。

## 技术栈确认
- 前端：无（本项目无前端页面）
- 后端：Golang
- 数据库：PostgreSQL
- 缓存：Redis
- 测试框架：Go 内置 testing + testify
- 构建工具：go build

## 运行环境
- 操作系统：Linux（Ubuntu 24.04）
- 部署方式：内网服务器

## 当前阶段
v0.1 - 项目初始化

## 待办清单
- [ ] 分析需求并拆解子任务

## 质量基线（每轮强制执行）
- [ ] 所有现有测试通过
- [ ] 项目构建通过（编译/打包无错误）
- [ ] lint / typecheck 零错误
- [ ] 关键路径有测试覆盖
```

### models.md（摘要）

```markdown
## 实体：User
| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| id | UUID | 是 | 主键 |
| username | string(3-64) | 是 | 唯一 |
| role | enum(admin, operator, viewer) | 是 | |

## 实体关系
User 1 ──── N Policy
Policy 1 ──── N LogRecord
```

### api-user.md（摘要）

```markdown
## POST /api/auth/register
### 请求体
| 字段 | 类型 | 必填 | 约束 |
|------|------|------|------|
| username | string | 是 | 3-64字符 |

### 成功响应
状态码: 201
{ "userId": "uuid", "username": "..." }
```

### permissions.md（摘要）

```markdown
| API | admin | operator | viewer |
|-----|-------|----------|--------|
| POST /api/auth/login | ✓ | ✓ | ✓ |
| GET /api/users | ✓ | ✗ | ✗ |
| GET /api/policies | ✓ | ✓ | ✓ |
| POST /api/policies | ✓ | ✓ | ✗ |
```

### flow-register-order.md（摘要）

```markdown
## 前置条件
系统中无该用户记录

## 步骤
### 步骤1：注册
调用 POST /api/auth/register → 取得 userId, token

### 步骤2：登录
调用 POST /api/auth/login → 取得新 token

## 后置条件
数据库新增 1 条用户记录
```

### constraints.md（摘要）

```markdown
## 国密算法
上报 HTTPS 支持 SM2/SM3/SM4 与 TLS 双栈，默认 auto 协商
## 性能
日志接收 ≥ 1000条/秒，策略匹配 P99 < 50ms
```

### pages.md

本项目无前端页面，`pages.md` 标注为"无前端"即可：
```markdown
**本项目无前端页面。**
所有功能通过后端 API 提供。
```

---

## 安全机制

### 目录访问控制（权限锁定）
- opencode 通过 `opencode.jsonc` 的 `permission` 配置实现路径级权限控制
- **`external_directory: "deny"`**：禁止 opencode 读写项目目录外的任何路径
- 文件读写限制在项目目录内，`.env` 文件默认禁止读取
- Shell 命令黑名单：`sudo`、`rm -rf /`、`chmod -R /*`、`mkfs`、`shutdown` 等危险命令被禁止
- 项目内操作（`go build`、`go test`、`git`、`edit`、`read`）不受影响
- 如需允许特定外部目录（如共享配置），可在 `opencode.jsonc` 中添加：
  ```jsonc
  "external_directory": {
    "*": "deny",
    "/path/to/allowed/**": "allow"
  }
  ```

### 安全边界（重要：黑名单的局限性）
- Shell 命令黑名单只是**第一道防线，本质可绕过**（如 `rm -rf .`、`find . -delete`、`sh -c 'rm -rf /'` 等变体）。模板已扩充黑名单覆盖常见自毁命令与 `git push --force`。
- 真正的防线是**分层防护**：`external_directory: "deny"`（目录锁）＋ 黑名单 ＋ prompt 硬约束 ＋ `.git` 安全快照。
- 每次会话开始时会生成 `.nightshift/safety.bundle`（`git bundle --all`），即使 agent 误删 `.git`，历史与回滚点仍可恢复：
  ```bash
  git clone .nightshift/safety.bundle /tmp/recover
  cd /tmp/recover && git checkout -b main
  ```

### 并发保护
- 每个项目使用 `flock` 文件锁，同一项目不会有两个会话同时运行
- 不同项目可以并行运行，互不干扰
- 锁文件位于 `.nightshift/session.lock`，已加入 `.gitignore`
- **陈旧锁自动清理**：锁文件超过 `LOCK_TIMEOUT_MINUTES`（默认 600 分钟）自动移除，防止进程崩溃后死锁

### 超时保护
- `nightly.sh` 用 `timeout` 命令包裹 opencode，超时自动终止
- 超时时间 = 会话时长 + 15 分钟宽限期
- 超时后发送告警通知

### 崩溃恢复
- 会话开始前检测未提交的改动，自动 `git stash` 保存
- 检测上次会话遗留的 `nightshift/*` 分支，在日报中报告
- `NIGHTSHIFT.md` 的「上次中断点」字段记录正在做的任务，下次会话据此恢复
- opencode 启动时会执行崩溃恢复检查，尝试合并遗留分支或标记问题

### 分支策略
- 每次会话创建唯一分支 `nightshift/YYYY-MM-DD-HHMM`，避免同日多会话冲突
- 所有改动在分支上完成，质量检查通过后合并回 `main`
- 合并后在 `main` 上重新跑测试验证
- 合并失败则保留分支待人工处理

### 预检机制
每次会话启动前自动检查：
- opencode 和 git 可用性
- 项目依赖是否安装（自动运行 `go mod download` / `npm install`）
- 数据库连通性（如配置了 `DATABASE_URL`）
- 项目是否可构建（编译/打包）

### 回滚
```bash
# 查看所有回滚点
git tag -l 'nightshift*'

# 回滚到某个会话之前
git reset --hard nightshift-rollback-20260617-220000

# 恢复崩溃恢复 stash
git stash list                    # 查找 nightshift-crash-recovery-* 条目
git stash pop stash@{0}           # 恢复
```

### 通知
- 在 `.nightshift/config` 中配置 `NIGHTSHIFT_NOTIFY_WEBHOOK`
- 支持 Slack webhook 或自定义 HTTP 端点
- 默认仅通知失败，设置 `NIGHTSHIFT_NOTIFY_FAILURE_ONLY=false` 可同时通知成功
- 通知内容包含：项目名、会话 ID、状态、耗时、问题摘要

---

## 文件结构全貌

```
/opt/nightshift/                    ← 框架（部署到服务器）
├── nightly.sh                      ← 定时调度的入口脚本
├── init-project.sh                 ← 一键创建新项目
├── cron.conf                       ← cron 配置参考
├── README.md                       ← 本文件
├── opencode-cli-usage.md           ← opencode 终端版使用手册
├── prompts/
│   ├── main-session.md             ← opencode 主控指令
│   └── code-review-agent.md        ← 代码审查子 agent 指令
└── templates/
    ├── NIGHTSHIFT.md               ← 项目使命模板
    ├── report.md                   ← 日报模板
    ├── opencode.jsonc              ← opencode 项目配置模板
    ├── api-example.md              ← API 规范模板
    ├── flow-example.md             ← 流程规范模板
    ├── models.md                   ← 数据模型模板
    ├── permissions.md              ← 权限矩阵模板
    ├── rules.md                    ← 策略 DSL 模板
    ├── constraints.md              ← 非功能约束模板
    ├── pages.md                    ← 前端页面模板（无前端时标注"无前端页面"）
    └── mock-platform.md             ← Mock 管理平台 spec（无真实平台时用）

/data/projects/my-system/           ← 你的项目（opencode 工作区）
├── NIGHTSHIFT.md                   ← 人机交接棒（含「上次中断点」字段）
├── opencode.jsonc                  ← opencode 项目配置（AI 提供商等）
├── .env.example                    ← 环境变量模板
├── .env                            ← 环境变量（gitignored）
├── .nightshift/                    ← 运行时状态（大部分已 gitignore）
│   ├── commands/                    ← Daemon: CLI 命令队列（gitignored）
│   ├── commands/processed/          ← Daemon: 已处理命令存档（gitignored）
│   ├── decisions/                   ← Daemon: agent 决策日志（gitignored，可用 nightshift decisions 查看）
│   ├── status.json                  ← Daemon: 运行状态（gitignored）
│   ├── safety.bundle                ← .git 安全快照（gitignored，用于灾难恢复）
│   ├── daemon.lock                  ← Daemon: 进程锁
│   ├── prompts/                    ← 运行时 prompt（自动同步）
│   ├── config                      ← 运行时配置（通知 webhook 等，gitignored）
│   └── session.lock                ← 会话锁文件（gitignored，自动管理）
├── specs/                          ← 规范文档（你来写）
│   ├── api-example.md              ← 模板（可删）
│   ├── api-user.md                 ← 用户模块接口
│   ├── api-policy.md               ← 策略模块接口
│   ├── flow-example.md             ← 模板（可删）
│   ├── flow-login-policy.md        ← 登录→配置策略 流程
│   ├── models.md                   ← 数据模型
│   ├── permissions.md              ← 权限矩阵
│   ├── rules.md                    ← 策略 DSL
│   ├── constraints.md              ← 非功能约束
│   └── pages.md                    ← 前端页面规格（无前端时标注"无前端页面"）
├── cmd/
│   ├── server/                       ← 检测器主入口
│   └── mock-server/                  ← Mock 管理平台（开发陪测，见 mock-platform.md）
├── internal/                         ← Go 内部包
├── pkg/                            ← Go 可复用包
├── reports/                        ← opencode 自动输出
│   ├── 2026-06-17-2200.md          ← 日报（含时间后缀，支持多会话）
│   └── review-2026-06-17-2200.md   ← 审查报告
└── .git/                           ← 含 nightshift-* 标签（用于回滚）
```

---

## 常见问题

**Q: opencode 会不会修改项目目录外的文件？**
A: 不会。opencode 的权限通过 `opencode.jsonc` 的 `permission` 配置锁定：`external_directory: "deny"` 禁止读写项目目录外的任何路径，`.env` 文件禁止读取，`sudo`/`rm -rf /`/`chmod -R /*` 等危险命令被黑名单拦截。所有文件操作限制在项目目录内。

**Q: opencode 会不会把代码写崩？**
A: 不会——每步都 TDD + 全量测试 + 构建验证 + lint 检查，代码审查子 agent 再扫一遍。任何导致测试/构建失败的问题都会自动修复。最差情况是某个任务没做完，下轮继续。

**Q: 会话中途崩溃了怎么办？**
A: nightly.sh 有多层保护：① 会话开始前创建 rollback tag（`git reset --hard nightshift-rollback-<timestamp>` 即可回滚）② 检测到未提交改动会自动 stash（`git stash list` 可查看）③ NIGHTSHIFT.md 的「上次中断点」字段记录了崩溃时正在做的任务，下轮会自动恢复或标记。④ 陈旧锁超过 10 小时自动清理，不会死锁。

**Q: 两个 cron 窗口重叠会冲突吗？**
A: 不会。nightly.sh 使用 flock 文件锁，同一项目的并发会话会自动跳过。不同项目则可并行运行。同一天可以跑多次（午休 + 夜间），每次生成独立的分支和报告。

**Q: opencode 超时了怎么办？**
A: nightly.sh 用 `timeout` 命令包裹 opencode，超时时间 = 设定时长 + 15 分钟缓冲。超时后会自动通知（如果配置了 webhook），并检查未提交改动。

**Q: 如果跑偏了方向怎么办？**
A: 更新 `NIGHTSHIFT.md` 的「总体目标」或对应 `specs/` 文件，下轮自动纠正。opencode 启动时会检测 specs 变更，优先调整与新规范冲突的代码。日报里也有「下次建议」帮你发现偏航信号。

**Q: 128k 上下文够用吗？多任务会不会溢出？**
A: 够。主控会话完成 Phase 1 任务拆解后，不做内联执行，而是将每个任务派发给子 agent——每个子 agent 拥有独立的干净上下文（通常 10-30k tokens）。主控只负责调度和合并结果。加上 `opencode.jsonc` 中 `prune: true` 自动清理旧 tool output、`reserved: 15000` 缓冲，以及 `main-session.md` 的分批读取 spec 策略，溢出的概率很低。

**Q: 怎么知道 opencode 有没有在干活？**
A: 看三样：① `git log` 有 commit ② `reports/` 有日报 ③ `/var/log/nightshift*.log` 有运行日志。如配置了 webhook，会话结束会自动推送通知。

**Q: 怎么回滚某次会话的改动？**
A: 每次会话有两个 tag：`nightshift-rollback-<timestamp>`（会话前的状态）和 `nightshift-<date>-<time>`（会话后的状态）。回滚到会话前：`git reset --hard nightshift-rollback-<timestamp>`。

**Q: 数据库 migration 会不会搞坏？**
A: opencode 遵循严格的 migration 规则：① 从不修改已提交的 migration，只创建新的 ② 每次变更都有对应的回滚 migration ③ migration 失败时自动回滚再重试 ④ 代码审查子 agent 专门检查 migration 安全性。

**Q: 支持 Go / Python / Rust 项目吗？**
A: 支持。opencode 启动时自动检测技术栈（通过 package.json / go.mod / requirements.txt / Cargo.toml），并使用对应的 build/test/lint 命令。

**Q: 内网环境无法联网，Go 依赖怎么管理？**
A: Nightshift 支持**离线 vendor 模式**。项目存在 `vendor/` 目录时：
- 所有 `go` 命令自动使用 `-mod=vendor`
- 禁止 `go get` / `go mod download` / `go mod tidy`
- 如需新依赖，agent 将包名写入 `.nightshift/deps-needed.txt`
- 人工在联网环境下载后执行 `go mod vendor` 更新 vendor/ 目录
- 如果 vendor/ 不存在，agent 会先尝试查找 `vendor-probeX.tar.gz` 或 `.nightshift/deps-needed.txt`，然后才标记任务阻塞
