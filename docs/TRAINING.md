# Nightshift 培训手册

Nightshift 是一套让 opencode 在闲时（夜间 / 午休 / 周末）自主推进项目开发的框架。

你只需要写好规范文档（specs/），配置定时任务或启动 daemon，每天早上看报告即可。opencode 会自己拆解任务、写代码、跑测试、构建、审查、出报告。

---

## 目录

1. [核心概念](#1-核心概念)
2. [架构设计](#2-架构设计)
3. [部署方案](#3-部署方案)
4. [项目初始化](#4-项目初始化)
5. [规范文档编写](#5-规范文档编写)
6. [Cron 定时模式](#6-cron-定时模式)
7. [Daemon 7x24 模式](#7-daemon-7x24-模式)
8. [Monorepo 多应用模式](#8-monorepo-多应用模式)
9. [安全机制](#9-安全机制)
10. [运维操作](#10-运维操作)
11. [故障与恢复](#11-故障与恢复)
12. [高级配置](#12-高级配置)
13. [常见问题](#13-常见问题)

---

## 1. 核心概念

### 1.1 什么是 Nightshift

Nightshift 不是一个代码生成器，而是一套**人机协作工作流框架**。它围绕 opencode（AI 编程代理）构建了一套闭环：

```
人 → 写规范文档（specs/）
     ↓
Nightshift 框架 → 调度 opencode
     ↓
opencode → 读 specs → 拆任务 → TDD → 写代码 → 测试 → 审查 → commit → 出报告
     ↓
人 → 看报告 → 改 specs（纠偏）
     ↓
（循环）
```

### 1.2 关键角色

| 角色 | 职责 | 何时参与 |
|------|------|---------|
| **人** | 写规范文档、制定目标、审核日报、纠偏 | 白天工作时间 |
| **Nightshift 框架** | 调度 opencode、管理分支/锁/回滚、时间预算 | 自动运行 |
| **opencode** | 读取 specs、拆解任务、TDD 实现、质量检查、写报告 | 闲时窗口内 |

### 1.3 两种运行模式

| 模式 | 触发方式 | 窗口时长 | 适用场景 |
|------|---------|---------|---------|
| **Cron 定时** | crontab 定时调用 nightly.sh | 固定（如每晚 8 小时） | 夜间无人值守，固定时段 |
| **Daemon 7x24** | nightshift CLI 启动守护进程 | 不限 / 可设预算 | 白天也有人，可随时纠偏 |

两者共用一个 flock 锁，同一项目不会同时运行。

### 1.4 核心设计原则

1. **规范驱动** — 没有 spec 不写代码，spec 就是 AI 的「需求文档」
2. **原子提交** — 每次 opencode 调用只做一个端点/一个字段/一个 bugfix
3. **TDD 优先** — 先写测试，确认失败，再写实现
4. **决策可追溯** — 所有 AI 自主决策记录在 .nightshift/decisions/
5. **崩溃不丢进度** — lock + stash + 中断点 + rollback tag 四层保护
6. **daemon 薄壳** — bash 层只做调度，AI 层负责所有开发工作

---

## 2. 架构设计

### 2.1 组件关系图

```
┌─────────────────────────────────────────────────────────────┐
│  /opt/nightshift/（框架目录）                                │
│  ├── nightshift-daemon ──────── daemon 守护进程脚本          │
│  ├── nightshift ─────────────── CLI 控制工具                 │
│  ├── nightly.sh ─────────────── cron 入口脚本                │
│  ├── init-project.sh ───────── 项目初始化脚本                │
│  ├── prompts/                                                │
│  │   ├── main-session.md ───── opencode 主控 prompt          │
│  │   └── code-review-agent.md ─ 代码审查子 agent prompt      │
│  └── templates/ ─────────────── 项目模板文件                 │
└─────────────────────────────────────────────────────────────┘
                        │
                        │（调度 opencode）
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  /data/projects/<project>/（项目目录）                       │
│  ├── NIGHTSHIFT.md ───────── 项目使命文件（人写、AI 读）     │
│  ├── specs/ ──────────────── 规范文档（人写）               │
│  ├── .nightshift/ ────────── 运行时状态（自动管理）          │
│  │   ├── status.json ─────── daemon 运行状态                │
│  │   ├── commands/ ───────── CLI 命令队列                   │
│  │   ├── decisions/ ──────── agent 决策日志                  │
│  │   ├── config ──────────── 通知/参数配置                  │
│  │   └── session.lock ────── 并发锁                        │
│  ├── reports/ ────────────── 自动生成的日报                 │
│  └── （项目源代码）                                          │
└─────────────────────────────────────────────────────────────┘
```

### 2.2 Daemon 状态机

```
                    start
                      │
                      ▼
               ┌───────────┐       resume       ┌───────────┐
      ┌─────── │  running  │ ─────────────────→ │            │
      │        └─────┬─────┘          ←────────── │   paused   │
      │              │               pause       └─────┬─────┘
      │              │stop                             │
      │              ▼                                 │stop
      │        ┌───────────┐                           │
      │        │ stopping  │ ←────────────────────────┘
      │        └─────┬─────┘
      │              │ do_cleanup()
      │              ▼
      │         ┌───────────┐
      └───────→ │   exit    │
                └───────────┘

    active mode: 当前阶段完成 → 自动拆解下批任务 → 继续 running
    idle mode:   当前阶段完成 → 进入 idle → 等待人工干预
```

### 2.3 Daemon 循环流程

```
while true:
  1. 处理 CLI 命令（stop/pause/resume/adjust）
  2. 检查状态（paused/idle → sleep; stopped → break; stopping → cleanup + exit）
  3. 检查时间预算（耗尽 → stopping）
  4. 检查品质关卡（需检查 → QUALITY_DUE=true）
  5. 调用 opencode 执行一个原子任务
  6. 失败则重试一次，仍失败记录 error decision
  7. 更新计数器
  8. idle 模式检测（当前阶段完成 → 切到 idle）
  → 回到第 1 步
```

### 2.4 品质关卡流程（精简版 / 已被 prompt 增强）

品质关卡每 5 个任务（可配置）触发一次，此时不执行新任务，而是做质量保证：

**第 1 轮：全量检查**
1. 全量测试 → 修复
2. 构建验证 → 修复
3. Lint 检查 → 修复
4. 代码审查（sub-agent）→ 修复 CRITICAL 问题
5. OPTIONAL 问题有时间则修

**第 2 轮：回归验证**
1. 全量测试 — 第 1 轮修复是否引入新问题
2. 构建 — 是否仍可编译
3. 仅修复新引入的问题

两轮后仍有问题则记录到 decisions，不阻塞 daemon。

---

## 3. 部署方案

### 3.1 前置要求

| 组件 | 最低版本 | 说明 |
|------|---------|------|
| Linux | Ubuntu 20.04+ | 仅支持 Linux |
| opencode | 最新版 | AI 编程代理 |
| Git | 2.30+ | 版本控制 |
| Python 3 | 3.8+ | JSON 处理（status.json） |
| Bash | 5.0+ | 框架脚本运行环境 |
| Go | 1.21+ | 仅在项目是 Go 时需要 |

### 3.2 部署框架

```bash
# 1. 将框架部署到服务器
scp -r nightshift/ user@server:/opt/
ssh user@server
chmod +x /opt/nightshift/*.sh
chmod +x /opt/nightshift/nightshift

# 2. 可选：添加到 PATH
ln -s /opt/nightshift/nightshift /usr/local/bin/nightshift
```

### 3.3 目录规划

```
/opt/nightshift/       ← 框架（只读，不修改）
/data/projects/        ← 项目工作区（每个项目一个子目录）
/var/log/nightshift/   ← 运行日志
```

### 3.4 日志配置

```bash
# 创建日志目录
mkdir -p /var/log/nightshift

# 配置 logrotate（防止日志占满磁盘）
cat > /etc/logrotate.d/nightshift <<EOF
/var/log/nightshift/*.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    copytruncate
}
EOF
```

---

## 4. 项目初始化

### 4.1 新建项目

```bash
# 初始化新项目
/opt/nightshift/init-project.sh /data/projects/my-system
```

此命令会：
1. 创建 Go 标准目录结构（cmd/、internal/、pkg/）
2. 生成 NIGHTSHIFT.md、.gitignore、.env.example
3. 复制 opencode.jsonc 配置模板
4. 复制 spec 模板到 specs/
5. 创建 .nightshift/ 目录（commands、decisions、config）
6. Git init + 初始 commit + 打 tag `nightshift-init`

### 4.2 初始化后的配置动作

```bash
cd /data/projects/my-system

# === 第一步：填写项目目标 ===
vi NIGHTSHIFT.md
# 修改「总体目标」「技术栈确认」「运行环境」

# === 第二步：编写规范文档 ===
# 按优先级顺序填写：
# 1. specs/models.md — 数据模型
# 2. specs/api-*.md — 接口定义
# 3. specs/permissions.md — 权限矩阵
# 4. specs/rules.md — 业务规则
# 5. specs/flow-*.md — 业务流程
# 6. specs/constraints.md — 非功能约束
# 7. specs/pages.md — 前端页面（无前端标注 "无前端页面"）

# === 第三步：配置 opencode ===
vi opencode.jsonc
# 配好 provider、model 等参数

# === 第四步：环境变量 ===
cp .env.example .env
vi .env

# === 第五步（可选）：配置通知 webhook ===
vi .nightshift/config
# 设置 NIGHTSHIFT_NOTIFY_WEBHOOK
```

### 4.3 从现有项目迁移为 Monorepo

```bash
/opt/nightshift/init-project.sh /data/projects/my-platform \
    --migrate-from /data/projects/old-app
```

迁移过程：
- cmd/server/ → cmd/old-app/
- internal/ → internal/old-app/
- specs/ → specs/old-app/
- 自动生成 NIGHTSHIFT.md 含「项目结构」「模块归属」表
- 创建 internal/common/ 目录用于共享模块

---

## 5. 规范文档编写

### 5.1 为什么规范文档这么重要

规范文档是人与 AI 之间**唯一的规格契约**。AI agent 完全依赖 specs/ 来理解要做什么。spec 写得越精确，AI 产出的代码越符合预期。反之，含糊的 spec 会导致 AI 做大量假设（记录在 decisions/ 中），需要人工逐条审核。

### 5.2 核心文件说明

| 文件 | 写什么 | 如果不写会怎样 |
|------|--------|--------------|
| **NIGHTSHIFT.md** | 项目目标、技术栈、运行环境、当前阶段 | AI 无从下手 |
| **models.md** | 实体、字段、类型、约束、关系 | AI 自己设计数据模型，可能和预期不符 |
| **api-*.md** | 接口路径、方法、参数、响应 | AI 不会创建 API 或创建不符合预期的 |
| **permissions.md** | 认证方式、鉴权矩阵 | AI 假设无认证或自己设计权限 |
| **rules.md** | 业务策略 DSL、定时任务 | AI 不会实现业务逻辑 |
| **flow-*.md** | 跨接口业务流程 | AI 只做单接口，不做联动 |
| **constraints.md** | 性能、加密、合规约束 | AI 不施加任何非功能约束 |
| **pages.md** | 前端路由、组件、状态 | 纯后端项目标注 "无前端页面" 即可 |

### 5.3 NIGHTSHIFT.md 编写规范

```markdown
# 项目：日志接收与策略处理上报系统

## 总体目标
一句话说明项目要做什么。详细目标可以多行，但要具体、可衡量。
例：构建一个接收日志、按策略处理、上报结果的系统。

## 技术栈确认
- 后端：Golang
- 数据库：PostgreSQL
- 缓存：Redis
- 测试框架：Go testing + testify
- 构建工具：go build

## 运行环境
- 操作系统：Linux（Ubuntu 24.04）
- 部署方式：内网服务器
- Go 版本：1.22+

## 当前阶段
v0.1 - 项目初始化阶段

## 待办清单
- [ ] 分析需求并拆解子任务

## 质量基线（每轮强制执行）
- [ ] 所有现有测试通过
- [ ] 项目构建通过
- [ ] lint / typecheck 零错误
- [ ] 关键路径有测试覆盖

## 特殊约束
- 日志接收 ≥ 1000条/秒
- 支持国密 SM2/SM3/SM4

## 上次中断点
无

## 最后一轮报告摘要
[自动填充]
```

**重点：**
- 「当前阶段」决定了 AI 现在聚焦做什么，要写具体、可完成的目标
- 「待办清单」由 AI 自动维护，人只需要维护「当前阶段」
- 「上次中断点」由 AI 自动填写和清理，崩溃恢复依赖此字段

### 5.4 models.md 编写规范

**黄金法则：能写成表格的一定写成表格。**

```markdown
## 实体：User

| 字段 | 类型 | 必填 | 唯一 | 默认值 | 说明 |
|------|------|------|------|--------|------|
| id | UUID | 是 | 是 | gen_random_uuid() | 主键 |
| username | VARCHAR(64) | 是 | 是 | - | 用户名，3-64 个字符 |
| email | VARCHAR(255) | 是 | 是 | - | 邮箱地址 |
| role | ENUM(admin,operator,viewer) | 是 | - | viewer | 角色 |
| created_at | TIMESTAMPTZ | 是 | - | now() | 创建时间 |
| updated_at | TIMESTAMPTZ | 是 | - | now() | 更新时间 |

## 实体关系
User 1 ──── N Policy  (一个用户拥有多个策略)
Policy 1 ──── N LogRecord  (一个策略产生多条记录)
```

**要点：**
- 类型要写数据库真实类型（VARCHAR(64) 而不是 string）
- 约束明确：必填、唯一、默认值都要标
- 关系用箭头图，一目了然

### 5.5 api-*.md 编写规范

一个模块一个文件，命名规范 `api-<module>.md`。

```markdown
# 用户认证 API

## POST /api/auth/register

### 请求体
| 字段 | 类型 | 必填 | 约束 |
|------|------|------|------|
| username | string | 是 | 3-64 字符，字母数字下划线 |
| password | string | 是 | 8-128 字符，至少 1 大写 1 数字 |
| email | string | 是 | 合法邮箱格式 |

### 成功响应
```
201 Created
{ "userId": "uuid", "username": "alice" }
```

### 错误响应
| 状态码 | 场景 |
|--------|------|
| 400 | 参数校验失败 |
| 409 | 用户名或邮箱已存在 |

## GET /api/users
...
```

### 5.6 编写优先级

按这个顺序填写，AI 可以逐步推进：

1. **NIGHTSHIFT.md** — 目标和环境（AI 需要先知道「做什么」「在哪做」）
2. **models.md** — 数据模型（数据库表结构是后面一切的基础）
3. **api-*.md** — 接口定义（有了模型和接口，AI 就能开始写代码）
4. **permissions.md** — 权限（接口写完后加权限保护）
5. **rules.md** — 业务规则（核心功能完成后加业务逻辑）
6. **flow-*.md** — 业务流程（单接口稳定后做联动）
7. **constraints.md** — 非功能约束（最后微调性能/安全）

---

## 6. Cron 定时模式

### 6.1 配置

```bash
crontab -e
```

典型配置：

```cron
# 每晚 22:00 启动，8 小时窗口
0 22 * * * /opt/nightshift/nightly.sh /data/projects/my-system 480 >> /var/log/nightshift/nightly.log 2>&1

# 午休时段 2 小时
0 12 * * * /opt/nightshift/nightly.sh /data/projects/my-system 120 >> /var/log/nightshift/nightly.log 2>&1

# 周六上午 6 小时长窗口
0 8 * * 6 /opt/nightshift/nightly.sh /data/projects/my-system 360 >> /var/log/nightshift/nightly.log 2>&1
```

### 6.2 nightly.sh 参数

```
nightly.sh <项目路径> [分钟数] [模型名]
```

| 参数 | 说明 | 默认值 |
|------|------|--------|
| 项目路径 | 必填 | - |
| 分钟数 | 会话时长 | 480（8 小时） |
| 模型名 | opencode 模型 | 省略则用默认 |

### 6.3 Cron 模式的执行流程

```
启动
 ├─ 预检：opencode + git 可用性、依赖安装、数据库连通性、构建验证
 ├─ 创建 rollback tag
 ├─ 创建 session 分支 nightshift/YYYY-MM-DD-HHMM
 ├─ 启动序列：读 NIGHTSHIFT.md → specs/ → 技术栈检测 → spec 一致性校验
 ├─ 任务执行（70% 时间预算）
 ├─ 质量迭代（20% 时间预算）
 ├─ 收尾（10% 时间预算）：生成日报、合并分支、打 tag、推送、通知
 └─ 结束
```

### 6.4 时间管理策略

opencode 被要求按以下比例分配时间：

| 阶段 | 时间比例 | 说明 |
|------|---------|------|
| Phase 2（任务执行） | 前 70% | 逐个执行待办任务 |
| Phase 3（质量迭代） | 中间 20% | 全量测试+构建+审查 |
| Phase 4（收尾） | 最后 10% | 生成报告、合并分支 |

剩余时间 < 30 分钟时，停止新任务，立即进入质量迭代。

### 6.5 结论：何时用 Cron

- ✅ 开发和测试是同一人的小项目
- ✅ 夜间无人值守，早上看报告
- ✅ 不需要实时调整方向的场景
- ❌ 需要频繁人工干预
- ❌ 多人同时操作同一项目

---

## 7. Daemon 7x24 模式

### 7.1 为什么要用 Daemon

Cron 模式下，AI 只在固定时间段工作。如果你白天也想让 AI 干活、或者需要随时纠正 AI 的错误方向，用 Daemon 模式。

**Daemon 的核心价值：人可以随时调整 AI 的方向，而不需要等 cron 窗口。**

### 7.2 启动 Daemon

```bash
# Active 模式（自动推进，不等人）
nightshift daemon start /data/projects/my-system

# Idle 模式（完成当前阶段后等待）
nightshift daemon start /data/projects/my-system --mode idle

# 限时 Active 模式（8 小时后自动停止）
nightshift daemon start /data/projects/my-system --budget 480m

# 限时 Idle 模式
nightshift daemon start /data/projects/my-system --mode idle --budget 480m
```

### 7.3 模式选择策略

| 模式 | 流程 | 适用场景 |
|------|------|---------|
| **active** | 完成任务 → 自动拆解下批任务 → 继续 → 无限循环 | 目标明确、任务量大、不需要频繁干预 |
| **idle** | 完成任务 → 检测阶段是否完成 → 是则等待、否则继续 | 希望 AI 做完一个阶段就停下来等检查 |

### 7.4 控制 Daemon

```bash
# 查看状态
nightshift status /data/projects/my-system
# 输出示例：
# 状态:     running
# 当前任务: Implement POST /api/auth/register
# 步骤:     write failing test
# 进度:     3/8 任务完成
# 耗时:     45 分钟
# 错误:     0

# 持续刷新状态（每 5 秒）
nightshift status /data/projects/my-system --watch

# 暂停（完成当前任务后暂停）
nightshift daemon pause /data/projects/my-system

# 恢复
nightshift daemon resume /data/projects/my-system

# 优雅停止（完成当前任务后退出）
nightshift daemon stop /data/projects/my-system

# 调整方向（追加指令到 NIGHTSHIFT.md）
nightshift adjust /data/projects/my-system "优先做用户登录模块，策略模块暂缓"

# 回滚到指定 tag
nightshift rollback /data/projects/my-system --tag nightshift-2026-07-08-2200

# 查看 agent 最近的决策日志
nightshift decisions /data/projects/my-system --last 10
```

### 7.5 Daemon 内部工作机制

**命令传递路径：**

```
CLI: nightshift adjust /path "先做XX"
  │
  ├─ 如果 daemon 在运行：写入 .nightshift/commands/cmd-*.json
  │     daemon 下个循环读取 → 执行 → 移到 commands/processed/
  │
  └─ 如果 daemon 不在运行：直接追加到 NIGHTSHIFT.md
        下次 daemon/cron 启动时生效
```

**状态持久化：**

每次循环结束后写入 `.nightshift/status.json`：
```json
{
  "project": "my-system",
  "state": "running",
  "mode": "active",
  "progress": {
    "tasks_completed": 12,
    "tasks_total": 20,
    "errors": 1
  },
  "current_task": {
    "name": "Implement POST /api/auth/login",
    "step": "writing implementation"
  }
}
```

**停止时的清理流程（do_cleanup）：**

```
1. stash 所有未提交改动
2. 合并 daemon 分支到 main/master
3. 打 tag ns-daemon-<timestamp>
4. 删除 daemon 会话分支
5. push 到远端
6. 生成 reports/<daemon-id>.md 报告
```

### 7.6 与 Cron 模式的共存规则

```
             ┌──────────┐
             │ flock 锁 │ ← 同一个 .nightshift/session.lock
             └────┬─────┘
                  │
       ┌──────────┴──────────┐
       │                     │
   ┌───▼───┐           ┌─────▼────┐
   │ cron  │           │  daemon  │
   └───────┘           └──────────┘

只允许一个运行。
daemon paused 也持有锁 → cron 无法启动。
如需 cron 夜间运行：下班前 nightshift daemon stop。
```

---

## 8. Monorepo 多应用模式

### 8.1 适用场景

当一个项目需要维护多个功能相似但模块有差异的应用时（如：基础版 + 高级版、总部版 + 分支机构版），使用 Monorepo 模式统一管理。

### 8.2 目录约定

```
my-platform/
├── cmd/
│   ├── base-app/main.go      ← 基座入口
│   └── derived-app/main.go   ← 衍生入口
├── internal/
│   ├── common/               ← 共享模块（两个 app 复用）
│   ├── base-app/             ← 基座独有
│   └── derived-app/          ← 衍生独有
├── specs/
│   ├── common/               ← 共享 spec
│   ├── base-app/             ← 基座 spec
│   └── derived-app/          ← 衍生 spec
└── NIGHTSHIFT.md ─────────── 含「项目结构」「模块归属」
```

### 8.3 模块归属表

NIGHTSHIFT.md 中的核心配置：

```markdown
## 模块归属

| 路径 | 归属 | 影响范围 |
|------|------|----------|
| internal/common/ | 共享 | base-app + derived-app |
| internal/base-app/ | base-app | base-app |
| internal/derived-app/ | derived-app | derived-app |
| cmd/base-app/ | base-app | base-app |
| cmd/derived-app/ | derived-app | derived-app |
```

**Agent 根据此表决定测试范围：**
- 改了 shared → 跑所有 app 的测试
- 改了 app-only → 只跑那个 app 的测试

### 8.4 创建衍生应用

```bash
nightshift project derive /data/projects/my-platform \
    --app derived-app --from base-app
```

自动执行：
- 创建 cmd/derived-app/ 和 internal/derived-app/
- 以 base-app 的 main.go 为模板
- 更新 NIGHTSHIFT.md 的项目结构和模块归属
- 追加初始化任务到待办清单

### 8.5 Monorepo 安全规则

工具脚本会强制：
- Agent 修改 shared 模块后必须 `go build ./cmd/...` 验证全量构建
- Agent 修改 shared 模块后必须 `go test ./cmd/...` 验证跨 app 测试
- Agent 不能混淆不同 app 的 spec 文件

---

## 9. 安全机制

### 9.1 权限控制

**目录访问：**
- opencode.jsonc 中 `external_directory: "deny"` 禁止 AI 访问项目目录外任何路径
- .env 文件被 opencode 禁止读取
- 危险命令黑名单：sudo、rm -rf /、chmod -R /*、mkfs、shutdown 等

**重要 — 黑名单的局限性与分层防护：**
- Shell 黑名单是**第一道防线，本质可绕过**（`rm -rf .`、`find . -delete`、`sh -c 'rm -rf /'` 等变体都不易穷举）。已扩充黑名单覆盖常见自毁命令与 `git push --force`，但**不能依赖它单独保证安全**。
- 实际防线是分层叠加：`external_directory: "deny"` ＋ 黑名单 ＋ prompt 硬约束 ＋ `.git` 安全快照（见 9.3）。

**如需例外（如共享配置目录）：**
```jsonc
"external_directory": {
  "*": "deny",
  "/data/shared-configs/**": "allow"
}
```

### 9.2 并发保护

```bash
# 锁机制
flock .nightshift/session.lock

# 陈旧锁清理：锁文件超过 600 分钟自动移除
# 防止进程崩溃后永久死锁
```

### 9.3 崩溃恢复（五层保护）

| 层次 | 机制 | 恢复方式 |
|------|------|---------|
| 1 | Rollback tag | `git reset --hard nightshift-rollback-<timestamp>` |
| 2 | Git stash | `git stash list` 查看 → `git stash pop` 恢复 |
| 3 | 中断点 | NIGHTSHIFT.md「上次中断点」记录崩溃时在做什么 |
| 4 | 陈旧锁清理 | 600 分钟后自动释放 |
| 5 | `.git` 安全快照 | `.nightshift/safety.bundle`（每次会话 `git bundle --all`），即使 `.git` 被误删也能恢复 |

**第 5 层恢复方式（.git 被误删时）：**
```bash
git clone .nightshift/safety.bundle /tmp/recover
cd /tmp/recover && git checkout -b main
```

### 9.4 超时保护

```bash
# nightly.sh 用 timeout 命令包裹 opencode
timeout <会话时长+15分钟> opencode run ...
```

超时后：
- opencode 进程被强制终止
- 通知 webhook（如已配置）
- 未提交改动留在 stash 中

### 9.5 分支策略

- 每次会话创建唯一分支：`nightshift/YYYY-MM-DD-HHMM`
- 多会话并行（不同小时）不冲突
- 质量检查通过后合并回 main
- 合并失败保留分支，待人工处理
- 合并后 main 上重新验证测试

---

## 10. 运维操作

### 10.1 日常巡检

```bash
# 查看 daemon 状态
nightshift status /data/projects/my-system

# 查看最近 commit
git log --oneline -20

# 查看日报
ls -lt reports/ | head -5
cat reports/$(ls -t reports/ | head -1)

# 查看运行日志
tail -100 /var/log/nightshift/nightly.log
```

### 10.2 方向纠偏

两个层次的纠偏：

| 方式 | 影响范围 | 生效时机 | 适用场景 |
|------|---------|---------|---------|
| `nightshift adjust` | 当前阶段优先级 | 下轮循环立即生效 | 调优先级、临时指令 |
| 直接编辑 specs/ | 长期规格 | 下轮循环检测到文件变更后 | 改接口定义、数据模型 |

### 10.3 回滚

```bash
# 查看所有 nightshift 标签
git tag -l 'nightshift*' | sort

# 回滚到某个会话之前的状态
git reset --hard nightshift-rollback-2026-07-08-220000

# 或通过 daemon CLI 回滚
nightshift rollback /data/projects/my-system \
    --tag nightshift-2026-07-08-220000
```

### 10.4 查看 Agent 决策

```bash
# 查看最近的决策
nightshift decisions /data/projects/my-system --last 20

# 直接查看 JSON 文件
cat .nightshift/decisions/dec-*.json | python3 -m json.tool
```

决策类型：
- **spec_assumption** — specs 中没有明确规定，AI 自己假设的
- **design_choice** — 多种实现方案，AI 选择了一种
- **todo_decompose** — 任务拆解记录
- **error** — 遇到的问题和处理方式

### 10.5 停止 Daemon 的正确方式

```bash
# ❌ 不要 kill -9 PID
# 这会导致锁文件残留、未提交工作丢失

# ✅ 优雅停止
nightshift daemon stop /data/projects/my-system
# daemon 完成当前任务 → do_cleanup() → merge + push → 释放锁

# ✅ 紧急停止（如果 daemon 无响应）
# 先尝试 stop 命令，等待 5 分钟
# 如果仍未退出，手动 kill 后清理：
rm -f /data/projects/my-system/.nightshift/session.lock
rm -f /data/projects/my-system/.nightshift/daemon.lock
```

---

## 11. 故障与恢复

### 11.1 常见故障及处理

| 现象 | 可能原因 | 处理方式 |
|------|---------|---------|
| Daemon 不工作了 | 暂停中 / 品质关卡中 / 模型 API 挂了 | `nightshift status` 查看状态；检查模型 API |
| 锁不释放 | Daemon 被 kill -9 | 手动删除 .nightshift/session.lock |
| opencode 反复失败 | 模型不可用 / token 耗尽 / 代码损坏 | 检查 API；手动 `git reset --hard rollback-tag` |
| 构建反复失败 | AI 引入了兼容性问题 | 回滚到上一个成功的 tag |
| 磁盘满了 | 大量 commit / stash / log | 清理旧分支：`git branch -d nightshift/*`；logrotate 配置 |

### 11.2 紧急恢复流程

```
1. nightshift daemon pause    # 暂停 daemon
2. nightshift status           # 确认状态
3. git log --oneline -20       # 查看最近提交
4. 判断问题：
   - 单个任务出问题：回滚该任务 → 手动修 → 恢复 daemon
   - 大面积崩：git reset --hard 上一个 rollback tag → 恢复 daemon
5. 修改 specs 或 NIGHTSHIFT.md 防止 AI 再次犯错
6. nightshift daemon resume    # 恢复
```

### 11.3 监控建议

```bash
# 添加 crontab 健康检查
*/30 * * * * /opt/nightshift/nightshift status /data/projects/my-system \
    >> /var/log/nightshift/health.log 2>&1

# 磁盘检查（防止 stash / 分支堆积占满磁盘）
0 6 * * * df -h /data/projects >> /var/log/nightshift/disk.log 2>&1
```

---

## 12. 高级配置

### 12.1 .nightshift/config 参数

```ini
# 通知 webhook（Slack 或自定义 HTTP）
NIGHTSHIFT_NOTIFY_WEBHOOK="https://hooks.slack.com/..."

# 仅在失败时通知（设置为 false 则成功也通知）
NIGHTSHIFT_NOTIFY_FAILURE_ONLY="true"

# 陈旧锁超时（分钟）- 超过此时间的锁自动清理
LOCK_TIMEOUT_MINUTES=600

# Daemon 默认模式：active（自动推进）或 idle（等人工）
DAEMON_DEFAULT_MODE=active

# 品质关卡间隔（每完成 N 个任务触发一次全量质量检查）
QUALITY_INTERVAL=5

# 最大并行子 agent 数（低并发模型设为 1）
MAX_PARALLEL_SUBAGENTS=1
```

### 12.2 调整 QUALITY_INTERVAL

| 项目阶段 | 建议值 | 理由 |
|---------|--------|------|
| 项目早期（快速迭代） | 10-15 | 减少质量检查频率，加快开发 |
| 项目中期（稳定推进） | 5（默认） | 平衡速度和质量 |
| 关键模块（安全相关） | 3 | 提高质量检查频率 |

### 12.3 调整 MAX_PARALLEL_SUBAGENTS

| 场景 | 建议值 | 理由 |
|------|--------|------|
| 自建模型（低并发） | 1 | 避免模型过载 |
| API 按量付费 | 2-3 | 加快速度但控制成本 |
| 企业部署（高并发） | 4-6 | 最大化并行效率 |

### 12.4 opencode.jsonc 关键配置

```jsonc
{
  "model": "deepseek-v4-pro",    // 模型名称
  "permission": {
    "external_directory": "deny"  // 禁止访问项目外路径
  },
  "prune": true,                  // 自动清理旧 tool output
  "reserved": 15000               // 上下文缓冲区（tokens）
}
```

---

## 13. 常见问题

**Q: AI 写的代码质量怎么样？**

每个任务经历多层检查：TDD 红绿重构 → 测试通过 → 构建通过 → lint 通过 → commit 前自审清单 → 品质关卡（code review sub-agent + 回归测试）。生产级项目建议人工 review 关键模块的 diff。

**Q: AI 会不会改坏已有功能？**

每个任务 commit 前跑完整构建和测试，品质关卡做全量回归。如果还是引入问题：① 回滚 ② 在 specs 中补充边界用例 ③ 下轮 AI 会学习。

**Q: 上下文会不会溢出？**

主控会话完成拆解后，将每个任务派发给子 agent（独立上下文），不直接执行。加上 prompt 要求的分批读 spec 策略 + prune 自动清理，溢出概率低。

**Q: 支持哪些技术栈？**

自动检测 go.mod / package.json / requirements.txt / Cargo.toml，使用对应的 build/test/lint 命令。支持 Go、Node.js、Python、Rust。

**Q: 内网无法联网怎么办？**

项目存在 vendor/ 目录时，go 命令自动使用 -mod=vendor，禁止 go get/go mod download。如需新依赖，AI 会把包名写入 .nightshift/deps-needed.txt，人工在联网环境下载后执行 go mod vendor。

**Q: 能同时跑多个项目吗？**

可以。不同项目使用各自的 session.lock，互不干扰。

**Q: 日报在哪里？如何阅读？**

reports/ 目录下，命名格式 `YYYY-MM-DD-HHMM.md`。日报包含：
- 完成的工作（含 commit 列表）
- 数据库变更
- 质量检查结果
- 需人类决策的事项
- 下次建议

**Q: AI 跑偏方向怎么办？**

两个途径纠正：
1. `nightshift adjust` — 快速调优先级
2. 编辑 specs/ — 修改规格定义

AI 每轮循环都会检测 specs 文件变更。

**Q: 回滚后 AI 会不会重蹈覆辙？**

如果只回滚不改 specs，AI 可能会再次犯同样的错误。正确做法：回滚 → 排查 specs 为什么没拦住 → 修改 specs → 让 AI 重新来。

---

## 附录：快速参考卡

```bash
# === 项目初始化 ===
/opt/nightshift/init-project.sh /data/projects/<name>

# === Cron 模式 ===
/opt/nightshift/nightly.sh /data/projects/<name> 480

# === Daemon 模式 ===
nightshift daemon start /data/projects/<name> [--mode idle] [--budget Nm]
nightshift daemon stop /data/projects/<name>
nightshift daemon pause /data/projects/<name>
nightshift daemon resume /data/projects/<name>
nightshift status /data/projects/<name> [--watch]
nightshift adjust /data/projects/<name> "<message>"
nightshift rollback /data/projects/<name> --tag <tag>
nightshift decisions /data/projects/<name> --last 10

# === Monorepo ===
/opt/nightshift/init-project.sh /data/projects/<name> --migrate-from <src>
nightshift project derive /data/projects/<name> --app <app> --from <base>

# === 回滚 ===
git tag -l 'nightshift*'
git reset --hard nightshift-rollback-<timestamp>

# === 日志 ===
tail -f /var/log/nightshift/*.log
```

---

## 14. 自主进化（门禁式）

Nightshift 允许在**受控、可回滚、有人工把关**的流程中进化自身。完整规则见框架根的
`EVOLUTION.md`（进化宪法），这里给人类侧的操作手册。

### 14.1 能进化什么 / 禁区

- **可进化**：`prompts/`、脚本（nightly.sh / daemon / CLI / init）、`agents/`、`templates/`、skill。
- **禁区（需人工发起 + 双重 review）**：门禁脚本（ci.yml / smoke.sh / trial.sh / .shellcheckrc）、`EVOLUTION.md` 自身。

### 14.2 发起一次进化（用 evolve.sh）

进化流程已封装成 `evolve.sh`，在框架仓库内执行：

```bash
cd /path/to/nightshift                # framework 仓库，不是项目仓库
./evolve.sh propose <name>            # ① 建 evolve/<name> 分支 + OpenSpec change 骨架
# ... agent 在分支上实施改动 ...
./evolve.sh verify <name>             # ② 自动验证（bash -n + shellcheck + smoke + trial）
./evolve.sh submit <name>             # ③ 生成 review.md + 提交
git push origin evolve/<name>
```

> 手工流程等价命令（不用 evolve.sh 时）：
> `git checkout -b evolve/<name>` → 改文件 → `bash tests/smoke.sh && bash tests/trial.sh` → `git push`。

### 14.2b 导入外部 skill

从外部（如 superpowers）吸收能力时，用导入脚本 + 风险扫描：

```bash
./tools/import-skill.sh /path/to/external-skill my-skill
# 脚本会复制到 .opencode/skills/my-skill/SKILL.md，并扫描网络/URL、危险命令、绝对路径
# ⚠ 只告警不删除，务必人工通读确认无注入后再合入
```

### 14.3 审阅与批准（③ 人工审批）

1. 看 agent 产出的 review 摘要（改动清单 + 验证结果 + 风险）。
2. CI 四道自动验证必须全绿。
3. 确认无误后合入：

```bash
git checkout main
git merge --no-ff evolve/<name> -m "evolve: <name>"
git tag evolve-$(date +%F)-<name>     # ④ 回滚点
git push origin main --tags
```

### 14.4 回滚一次进化

```bash
git revert <merge-commit>             # 撤销合入，保留历史
# 或
git reset --hard <上一 tag>           # 硬回滚（慎用）
```

### 14.5 部署同步

合入 `main` 后，在生产服务器同步：

```bash
cd /opt/nightshift && git pull origin main
```

> 部署副本永远通过 git 更新，不要直接在 `/opt/nightshift/` 手工改文件。

### 14.6 门禁脚本本身要改怎么办

禁区文件（ci.yml / smoke.sh / trial.sh / .shellcheckrc / EVOLUTION.md）的变更**不由 agent
发起**：由人工直接修改 + 提交，且需第二人 review。这是防止「检查进化的进化」被改坏。
