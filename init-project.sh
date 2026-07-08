#!/bin/bash
# init-project.sh - Initialize a new project for Nightshift
# Usage: init-project.sh <project-dir>

set -euo pipefail

PROJECT_DIR="${1:-}"

if [ -z "$PROJECT_DIR" ]; then
    echo "Usage: init-project.sh <project-dir>"
    exit 1
fi

NIGHTSHIFT_FRAMEWORK="$(dirname "$(readlink -f "$0")")"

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
