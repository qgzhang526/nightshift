#!/bin/bash
# init-project.sh - Initialize a new project for Nightshift
# Usage: init-project.sh <project-dir> [--migrate-from <source-dir>]
#
#   <project-dir>     Target project directory (created if not exists)
#   --migrate-from    Migrate an existing single-app project into a Monorepo base

set -euo pipefail

PROJECT_DIR="${1:-}"
MIGRATE_SOURCE=""

shift 2>/dev/null || true
while [ $# -gt 0 ]; do
    case "$1" in
        --migrate-from)
            MIGRATE_SOURCE="${2:-}"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

if [ -z "$PROJECT_DIR" ]; then
    echo "Usage: init-project.sh <project-dir> [--migrate-from <source-dir>]"
    exit 1
fi

NIGHTSHIFT_FRAMEWORK="$(dirname "$(readlink -f "$0")")"

# ---- migrate_from: Migrate existing project to Monorepo base ----
migrate_from() {
    local SOURCE_DIR="$1"
    local SOURCE_NAME TARGET_NAME

    if [ ! -d "$SOURCE_DIR" ]; then
        echo "错误: 源项目目录不存在: $SOURCE_DIR"
        exit 1
    fi

    SOURCE_DIR="$(readlink -f "$SOURCE_DIR")"
    SOURCE_NAME="$(basename "$SOURCE_DIR")"
    TARGET_NAME="$(basename "$PROJECT_DIR")"

    if [ -d "$PROJECT_DIR" ] && [ -n "$(ls -A "$PROJECT_DIR" 2>/dev/null)" ]; then
        echo "错误: 目标目录已存在且非空: $PROJECT_DIR"
        echo "请选择空目录，或手动移除后重试。"
        exit 1
    fi

    echo "=== Nightshift Monorepo 基座迁移 ==="
    echo "源项目:   $SOURCE_DIR ($SOURCE_NAME)"
    echo "目标项目: $PROJECT_DIR ($TARGET_NAME)"
    echo ""

    # ---- 1. Create Monorepo directory structure ----
    mkdir -p "$PROJECT_DIR"
    mkdir -p "$PROJECT_DIR/cmd/$SOURCE_NAME"
    mkdir -p "$PROJECT_DIR/internal/common"
    mkdir -p "$PROJECT_DIR/internal/$SOURCE_NAME"
    mkdir -p "$PROJECT_DIR/pkg"
    mkdir -p "$PROJECT_DIR/specs/$SOURCE_NAME"
    mkdir -p "$PROJECT_DIR/specs/common"
    mkdir -p "$PROJECT_DIR/reports"
    mkdir -p "$PROJECT_DIR/.nightshift/commands"
    mkdir -p "$PROJECT_DIR/.nightshift/commands/processed"
    mkdir -p "$PROJECT_DIR/.nightshift/decisions"
    mkdir -p "$PROJECT_DIR/.nightshift/prompts"

    # ---- 2. Copy source code into Monorepo layout ----
    if [ -d "$SOURCE_DIR/cmd/server" ]; then
        cp -r "$SOURCE_DIR/cmd/server/." "$PROJECT_DIR/cmd/$SOURCE_NAME/" 2>/dev/null || true
        echo "[OK] cmd/server/ → cmd/$SOURCE_NAME/"
    elif [ -d "$SOURCE_DIR/cmd" ]; then
        cp -r "$SOURCE_DIR/cmd/." "$PROJECT_DIR/cmd/$SOURCE_NAME/" 2>/dev/null || true
        echo "[OK] cmd/ → cmd/$SOURCE_NAME/"
    fi

    if [ -d "$SOURCE_DIR/internal" ]; then
        cp -r "$SOURCE_DIR/internal/." "$PROJECT_DIR/internal/$SOURCE_NAME/" 2>/dev/null || true
        echo "[OK] internal/ → internal/$SOURCE_NAME/"
    fi

    if [ -d "$SOURCE_DIR/pkg" ]; then
        cp -r "$SOURCE_DIR/pkg/." "$PROJECT_DIR/pkg/" 2>/dev/null || true
        echo "[OK] pkg/ copied"
    fi

    if [ -d "$SOURCE_DIR/specs" ]; then
        cp -r "$SOURCE_DIR/specs/." "$PROJECT_DIR/specs/$SOURCE_NAME/" 2>/dev/null || true
        echo "[OK] specs/ → specs/$SOURCE_NAME/ (旧扁平文件请人工确认后清理)"
    fi

    if [ -f "$SOURCE_DIR/go.mod" ]; then
        cp "$SOURCE_DIR/go.mod" "$PROJECT_DIR/go.mod"
        sed -i "s/^module .*/module $TARGET_NAME/" "$PROJECT_DIR/go.mod" 2>/dev/null || true
        echo "[OK] go.mod copied (module: $TARGET_NAME)"
    fi
    if [ -f "$SOURCE_DIR/go.sum" ]; then
        cp "$SOURCE_DIR/go.sum" "$PROJECT_DIR/go.sum"
        echo "[OK] go.sum copied"
    fi
    if [ -d "$SOURCE_DIR/vendor" ]; then
        cp -r "$SOURCE_DIR/vendor" "$PROJECT_DIR/" 2>/dev/null || true
        echo "[OK] vendor/ copied"
    fi

    # ---- 3. Copy framework files ----
    cp "$NIGHTSHIFT_FRAMEWORK/templates/opencode.jsonc" "$PROJECT_DIR/opencode.jsonc" 2>/dev/null || true
    cp "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md" "$PROJECT_DIR/.nightshift/prompts/main-session.md" 2>/dev/null || true
    cp "$NIGHTSHIFT_FRAMEWORK/prompts/code-review-agent.md" "$PROJECT_DIR/.nightshift/prompts/code-review-agent.md" 2>/dev/null || true

    # ---- 4. Generate .nightshift/config ----
    cat > "$PROJECT_DIR/.nightshift/config" <<'CONFIGEOF'
# Nightshift runtime configuration
# AI 编码代理：opencode | claude（需在 agents/ 目录有对应适配脚本）
AGENT=opencode
NIGHTSHIFT_NOTIFY_WEBHOOK=""
NIGHTSHIFT_NOTIFY_FAILURE_ONLY="true"
LOCK_TIMEOUT_MINUTES=600
DAEMON_DEFAULT_MODE=active
QUALITY_INTERVAL=5
MAX_PARALLEL_SUBAGENTS=1
CONFIGEOF

    # ---- 5. Generate .env.example from source or template ----
    if [ -f "$SOURCE_DIR/.env.example" ]; then
        cp "$SOURCE_DIR/.env.example" "$PROJECT_DIR/.env.example"
    else
        cat > "$PROJECT_DIR/.env.example" <<'ENVEOF'
DATABASE_URL=postgresql://user:password@localhost:5432/mydb
REDIS_URL=redis://localhost:6379
JWT_SECRET=change-me-in-production
JWT_EXPIRES_IN=24h
API_KEY=change-me
PORT=3000
ENVEOF
    fi

    # ---- 6. Generate .gitignore ----
    cat > "$PROJECT_DIR/.gitignore" <<'GITIGNOREEOF'
/bin/
*.exe
*.exe~
*.dll
*.so
*.dylib
*.test
*.out
go.work
node_modules/
dist/
build/
venv/
.venv/
__pycache__/
*.pyc
target/
.env
.env.local
*.log
.DS_Store
.idea/
.vscode/
*.swp
*.swo
.nightshift/*.lock
.nightshift/config
.nightshift/*.log
.nightshift/status.json
.nightshift/safety.bundle
.nightshift/commands/
.nightshift/decisions/
coverage/
GITIGNOREEOF

    # ---- 7. Generate NIGHTSHIFT.md with Monorepo metadata ----
    local src_nightshift="$SOURCE_DIR/NIGHTSHIFT.md"
    local src_goal="[从 $SOURCE_NAME 迁移而来]"
    local src_tech=""
    local src_env=""
    local src_phase="v0.1 - 项目初始化"
    local src_constraints=""

    if [ -f "$src_nightshift" ]; then
        src_goal=$(grep -A1 '总体目标' "$src_nightshift" 2>/dev/null | tail -1 | sed 's/^[# ]*//' || echo "$src_goal")
        src_phase=$(grep -v '^<!--' "$src_nightshift" 2>/dev/null | grep -v '-->' | grep -E '^v[0-9]|^[^-*#]' | head -1 | sed 's/^[[:space:]]*//' || echo "$src_phase")
        local tech_block=$(sed -n '/技术栈确认/,/^## /p' "$src_nightshift" 2>/dev/null | grep -v '^## ' | grep -v '^<!--' | grep -v '-->' || echo "")
        src_tech="${tech_block:- - 后端：Golang\n  - 测试框架：Go 内置 testing + testify\n  - 构建工具：go build}"
        local env_block=$(sed -n '/运行环境/,/^## /p' "$src_nightshift" 2>/dev/null | grep -v '^## ' | grep -v '^<!--' | grep -v '-->' || echo "")
        src_env="${env_block:- - 操作系统：Linux（Ubuntu 24.04）\n  - 部署方式：内网服务器\n  - Go 版本：1.22+}"
        local cons_block=$(sed -n '/特殊约束/,/^## /p' "$src_nightshift" 2>/dev/null | grep -v '^## ' | grep -v '^<!--' | grep -v '-->' || echo "")
        src_constraints="${cons_block}"
    fi

    cat > "$PROJECT_DIR/NIGHTSHIFT.md" <<NSEOF
# 项目：$TARGET_NAME

## 总体目标
$src_goal

## 技术栈确认
$src_tech

## 运行环境
$src_env

## 项目结构
- 类型：Monorepo（基座 + 衍生）
- 基座应用：$SOURCE_NAME
  构建产物：bin/$SOURCE_NAME
  说明：从 $SOURCE_DIR 迁移的原系统

## 模块归属
| 路径 | 归属 | 影响范围 |
|------|------|----------|
| internal/common/ | 共享 | $SOURCE_NAME |
| internal/$SOURCE_NAME/ | $SOURCE_NAME | $SOURCE_NAME |
| cmd/$SOURCE_NAME/ | $SOURCE_NAME | $SOURCE_NAME |

## 当前阶段
$src_phase

## 初始化步骤
- [ ] [共享] 分析基座代码，识别可下沉到 internal/common/ 的共享模块
- [ ] [共享] 创建 Monorepo 通用基础设施（配置、日志、中间件）

## 待办清单
- [ ] 审查迁移后的目录结构，确认模块归属表
- [ ] 验证基座应用构建：go build ./cmd/$SOURCE_NAME/

## 质量基线（每轮强制执行）
- [ ] 所有现有测试通过
- [ ] 项目构建通过（编译/打包无错误）
- [ ] lint / typecheck 零错误
- [ ] 关键路径有测试覆盖

## 特殊约束
$src_constraints

## 上次中断点
无

## 最后一轮报告摘要
[$(date '+%Y-%m-%d')] Monorepo 迁移完成。源项目: $SOURCE_DIR。请检查「项目结构」和「模块归属」section。
NSEOF

    echo "[OK] NIGHTSHIFT.md generated with Monorepo metadata"

    # ---- 8. Create placeholder README ----
    cat > "$PROJECT_DIR/README.md" <<READMEEOF
# $TARGET_NAME

Monorepo 项目，由 Nightshift 从 \`$SOURCE_NAME\` 迁移而来。

## 构建

\`\`\`bash
# 构建基座
go build ./cmd/$SOURCE_NAME/

# 构建所有
go build ./cmd/...
\`\`\`

## 目录结构

\`\`\`
cmd/$SOURCE_NAME/       ← 基座应用入口
internal/common/         ← 共享模块（待填充）
internal/$SOURCE_NAME/   ← 基座独有模块
specs/$SOURCE_NAME/      ← 基座 spec
specs/common/            ← 共享 spec
\`\`\`
READMEEOF

    # ---- 9. Git init and initial commit ----
    cd "$PROJECT_DIR"
    git init 2>/dev/null || true
    git branch -M main 2>/dev/null || true
    git add -A
    git commit -m "nightshift: migrate from $SOURCE_NAME — Monorepo base setup" 2>/dev/null || true
    git tag nightshift-monorepo-init 2>/dev/null || true
    echo "[OK] Git initialized and initial commit created"

    # ---- 10. Log migration in source project ----
    if [ -f "$SOURCE_DIR/NIGHTSHIFT.md" ]; then
        local migrate_log="\n- [迁移日志 $(date '+%Y-%m-%d %H:%M')] 已迁移至 Monorepo: $PROJECT_DIR（基座名: $SOURCE_NAME）"
        echo "$migrate_log" >> "$SOURCE_DIR/NIGHTSHIFT.md" 2>/dev/null || {
            echo "[WARN] 无法写入源项目迁移日志: $SOURCE_DIR/NIGHTSHIFT.md"
        }
    fi

    echo ""
    echo "=== Monorepo 基座迁移完成 ==="
    echo "目标: $PROJECT_DIR"
    echo ""
    echo "下一步:"
    echo "  1. cd $PROJECT_DIR"
    echo "  2. 验证构建: go build ./cmd/$SOURCE_NAME/"
    echo "  3. 审查 NIGHTSHIFT.md「项目结构」和「模块归属」"
    echo "  4. 识别可下沉到 internal/common/ 的共享模块"
    echo "  5. 衍生新应用: nightshift project derive $PROJECT_DIR --app <name> --from $SOURCE_NAME"
    echo ""
    echo "Rollback: git reset --hard nightshift-monorepo-init"
}

# ---- Main: dispatch based on --migrate-from ----
if [ -n "$MIGRATE_SOURCE" ]; then
    migrate_from "$MIGRATE_SOURCE"
    exit 0
fi

echo "Initializing Nightshift project at: $PROJECT_DIR"

# Create project directory
mkdir -p "$PROJECT_DIR"
cd "$PROJECT_DIR"

# Initialize git if not already
if [ ! -d ".git" ]; then
    git init
    git branch -M main
    echo "Git repository initialized (default branch: main)."
fi

# Create directory structure
mkdir -p reports

# Daemon mode directories
mkdir -p .nightshift/commands
mkdir -p .nightshift/commands/processed
mkdir -p .nightshift/decisions

mkdir -p specs

# Create Go project structure (standard layout)
mkdir -p cmd/server
mkdir -p internal
mkdir -p pkg
echo "Go project structure created (cmd/, internal/, pkg/)."

# Copy NIGHTSHIFT.md template
if [ ! -f "NIGHTSHIFT.md" ]; then
    cp "$NIGHTSHIFT_FRAMEWORK/templates/NIGHTSHIFT.md" ./NIGHTSHIFT.md
    echo "NIGHTSHIFT.md created."
fi

# Copy opencode project config
if [ ! -f "opencode.jsonc" ]; then
    cp "$NIGHTSHIFT_FRAMEWORK/templates/opencode.jsonc" ./opencode.jsonc 2>/dev/null || true
    echo "opencode.jsonc created."
fi

# Copy Claude Code project memory (harmless if unused; needed when AGENT=claude)
if [ ! -f "CLAUDE.md" ]; then
    cp "$NIGHTSHIFT_FRAMEWORK/templates/CLAUDE.md" ./CLAUDE.md 2>/dev/null || true
    echo "CLAUDE.md created."
fi

# Copy prompts to project's .nightshift/ for opencode runtime access
mkdir -p .nightshift/prompts
cp "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md" ./.nightshift/prompts/main-session.md 2>/dev/null || true
cp "$NIGHTSHIFT_FRAMEWORK/prompts/code-review-agent.md" ./.nightshift/prompts/code-review-agent.md 2>/dev/null || true
echo ".nightshift/ prompts copied."

# Copy spec templates
if [ ! -f "specs/api-example.md" ]; then
    cp "$NIGHTSHIFT_FRAMEWORK/templates/api-example.md" ./specs/api-example.md 2>/dev/null || true
    echo "specs/api-example.md created."
fi

if [ ! -f "specs/flow-example.md" ]; then
    cp "$NIGHTSHIFT_FRAMEWORK/templates/flow-example.md" ./specs/flow-example.md 2>/dev/null || true
    echo "specs/flow-example.md created."
fi

for template in models permissions rules constraints pages; do
    if [ ! -f "specs/$template.md" ]; then
        cp "$NIGHTSHIFT_FRAMEWORK/templates/$template.md" "./specs/$template.md" 2>/dev/null || true
        echo "specs/$template.md created."
    fi
done

# Create .nightshift config file for notification and runtime settings
cat > .nightshift/config <<'CONFIG'
# Nightshift runtime configuration
# This file is gitignored — safe to put URLs and tokens here.

# AI 编码代理：opencode | claude（需在 agents/ 目录有对应适配脚本）
# 也可用环境变量 NIGHTSHIFT_AGENT 全局覆盖
AGENT=opencode

# Notification settings (optional)
# Set NIGHTSHIFT_NOTIFY_WEBHOOK to receive session completion/failure notifications
# Supported formats: https://hooks.slack.com/... or http://internal-server/webhook
NIGHTSHIFT_NOTIFY_WEBHOOK=""

# Notify on failure only (skip success notifications)
# Set to "false" to notify on both success and failure
NIGHTSHIFT_NOTIFY_FAILURE_ONLY="true"

# Session protection: max lock duration in minutes (default 600 = 10 hours)
# Stale locks older than this are automatically removed
LOCK_TIMEOUT_MINUTES=600

# Daemon mode settings
# Default behavior when current phase is complete: active (auto-decompose next) or idle (wait)
DAEMON_DEFAULT_MODE=active

# Run full quality check (tests+build+lint+review) every N completed tasks
QUALITY_INTERVAL=5

# Max concurrent sub-agents (default 1 = serial, for low-concurrency model servers)
MAX_PARALLEL_SUBAGENTS=1
CONFIG
echo ".nightshift/config created."

# Create .env.example for environment variables
cat > .env.example <<'ENVEXAMPLE'
# Database
DATABASE_URL=postgresql://user:password@localhost:5432/mydb

# Redis (if needed)
REDIS_URL=redis://localhost:6379

# JWT
JWT_SECRET=change-me-in-production
JWT_EXPIRES_IN=24h

# API Key (for machine-to-machine auth)
API_KEY=change-me

# Server
PORT=3000
LOG_INGEST_PORT=8080
ENVEXAMPLE
echo ".env.example created."

# Create .gitignore
cat > .gitignore <<'GITIGNORE'
# Go
/bin/
# vendor/ — 不忽略！内网环境 vendor 目录需要提交到 git，作为离线依赖源
*.exe
*.exe~
*.dll
*.so
*.dylib
*.test
*.out
go.work

# Node.js (if applicable)
node_modules/
dist/
build/

# Python (if applicable)
venv/
.venv/
__pycache__/
*.pyc

# Rust (if applicable)
target/

# Environment & secrets
.env
.env.local

# OS & editor
*.log
.DS_Store
.idea/
.vscode/
*.swp
*.swo

# Nightshift
.nightshift/*.lock
.nightshift/config
.nightshift/*.log
.nightshift/status.json
.nightshift/safety.bundle
.nightshift/commands/
.nightshift/decisions/
coverage/
GITIGNORE

# Initialize Go module if go is available and go.mod doesn't exist
if ! [ -f "go.mod" ] && command -v go &>/dev/null; then
    go mod init "$(basename "$PROJECT_DIR")" 2>/dev/null || true
    echo "go.mod initialized."
fi

# Create vendor directory for offline dependency management
if [ -f "go.mod" ] && [ ! -d "vendor" ] && command -v go &>/dev/null; then
    go mod vendor 2>/dev/null || true
    echo "vendor/ created (offline dependency mode)."
fi

# Create initial README (placeholder)
cat > README.md <<'README'
# [Project Name]

[Project description from NIGHTSHIFT.md]

## Getting Started

```bash
# Copy and edit environment config
cp .env.example .env
# Edit .env with your database and service credentials

# Go: download dependencies
go mod download

# Go: 更新 vendor（下载新依赖后执行）
go mod vendor

# Run
go run cmd/server/main.go

# Build
go build -o bin/server ./cmd/server
```
README

# Initial commit
git add -A
git commit -m "nightshift: project initialization" 2>/dev/null || true

# Tag initial state as rollback point
git tag nightshift-init 2>/dev/null || true

echo ""
echo "Project initialized successfully!"
echo ""
echo "Next steps:"
echo "  1. Edit NIGHTSHIFT.md — fill in project goals and tech stack"
echo "  2. Edit specs/ — fill in API, model, permission, and other specs"
echo "  3. Edit opencode.jsonc — configure AI provider/model (if needed)"
echo "  4. Edit .nightshift/config — set notification webhook (optional)"
echo "  5. Copy .env.example to .env — fill in database/service credentials"
echo "  6. 运行模式选择:"
echo "     - Cron 定时: crontab -e  (see cron.conf for examples)"
echo "     - 手动单次: nightshift/nightly.sh $PROJECT_DIR 30"
echo "     - Daemon 全时: nightshift daemon start $PROJECT_DIR"
echo "       (启动后用 nightshift status $PROJECT_DIR 查看状态)"
echo "       (用 nightshift daemon stop $PROJECT_DIR 停止)"
echo "  7. 注意事项: daemon 和 cron 共用一个锁，同一时间只能运行一个"
echo ""
echo "Rollback: git reset --hard nightshift-init"
