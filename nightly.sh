#!/bin/bash
# nightly.sh - Nightshift autonomous development orchestrator
# Usage: nightly.sh <project-dir> [duration-minutes] [model]
# Environment: Linux Ubuntu 24.04, Golang projects, no frontend

set -euo pipefail

PROJECT_DIR="${1:-}"
DURATION_MINUTES="${2:-480}"
MODEL="${3:-}"

if [ -z "$PROJECT_DIR" ]; then
    echo "Usage: nightly.sh <project-dir> [duration-minutes] [model]"
    exit 1
fi

# Resolve absolute path
PROJECT_DIR="$(readlink -f "$PROJECT_DIR")"

# Log directory: overridable (default /var/log) so non-root / test runs can use a writable path.
LOG_DIR="${NIGHTSHIFT_LOG_DIR:-/var/log}"
LOG_FILE="$LOG_DIR/nightshift-$(date +%Y%m%d-%H%M%S).log"
NIGHTSHIFT_FRAMEWORK="$(dirname "$(readlink -f "$0")")"
LOCK_FILE="$PROJECT_DIR/.nightshift/session.lock"
START_TIME=$(date +%s)
START_TIMESTAMP=$(date -u +%FT%TZ)

# ---- Notification function ----
notify() {
    local title="$1"
    local body="$2"
    local status="$3"  # success / failure / warning

    log "[NOTIFY] $title: $body (status=$status)"

    if [ -n "${NOTIFY_WEBHOOK:-}" ]; then
        local payload
        payload=$(python3 -c "
import json, sys
print(json.dumps({
    'title': sys.argv[1],
    'body': sys.argv[2],
    'status': sys.argv[3],
    'project': sys.argv[4],
    'session': sys.argv[5],
    'timestamp': sys.argv[6]
}))
" "$title" "$body" "$status" "$(basename "$PROJECT_DIR")" "${SESSION_ID:-unknown}" "$(date -u +%FT%TZ)" 2>/dev/null || echo '{}')
        curl -s -o /dev/null -X POST "$NOTIFY_WEBHOOK" \
            -H "Content-Type: application/json" \
            -d "$payload" 2>/dev/null || true
    fi
}

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

mkdir -p "$LOG_DIR"

# Clean up old log files (keep last 30 days)
find "$LOG_DIR" -name "nightshift-*.log" -mtime +30 -delete 2>/dev/null || true

log "=== Nightshift session starting ==="
log "Project: $PROJECT_DIR"
log "Duration: ${DURATION_MINUTES} minutes"
log "Framework: $NIGHTSHIFT_FRAMEWORK"

# ---- Step 0: Project initialization (first run) ----
if [ ! -d "$PROJECT_DIR" ]; then
    log "Project directory does not exist. Running init-project.sh..."
    bash "$NIGHTSHIFT_FRAMEWORK/init-project.sh" "$PROJECT_DIR"
fi

if [ ! -f "$PROJECT_DIR/NIGHTSHIFT.md" ]; then
    log "Copying NIGHTSHIFT.md template..."
    cp "$NIGHTSHIFT_FRAMEWORK/templates/NIGHTSHIFT.md" "$PROJECT_DIR/NIGHTSHIFT.md"
fi

# Ensure project has prompt files for opencode runtime access (sync each run)
mkdir -p "$PROJECT_DIR/.nightshift/prompts"
cp "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md" "$PROJECT_DIR/.nightshift/prompts/main-session.md" 2>/dev/null || true
cp "$NIGHTSHIFT_FRAMEWORK/prompts/code-review-agent.md" "$PROJECT_DIR/.nightshift/prompts/code-review-agent.md" 2>/dev/null || true

# Ensure reports directory exists
mkdir -p "$PROJECT_DIR/reports"

# ---- Load project-level config (safe parsing, no source) ----
if [ -f "$PROJECT_DIR/.nightshift/config" ]; then
    NIGHTSHIFT_NOTIFY_WEBHOOK=$(grep -E '^NIGHTSHIFT_NOTIFY_WEBHOOK=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^NIGHTSHIFT_NOTIFY_WEBHOOK=//' | tr -d '"' || echo "")
    NIGHTSHIFT_NOTIFY_FAILURE_ONLY=$(grep -E '^NIGHTSHIFT_NOTIFY_FAILURE_ONLY=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^NIGHTSHIFT_NOTIFY_FAILURE_ONLY=//' | tr -d '"' || echo "")
    LOCK_TIMEOUT_MINUTES_CFG=$(grep -E '^LOCK_TIMEOUT_MINUTES=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^LOCK_TIMEOUT_MINUTES=//' | tr -d '"' || echo "")
    AGENT_CFG=$(grep -E '^AGENT=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^AGENT=//' | tr -d '"' || echo "")
    [ -n "$NIGHTSHIFT_NOTIFY_WEBHOOK" ] && log "Config: NOTIFY_WEBHOOK loaded"
    [ -n "$LOCK_TIMEOUT_MINUTES_CFG" ] && log "Config: LOCK_TIMEOUT_MINUTES=$LOCK_TIMEOUT_MINUTES_CFG"
    log "Loaded .nightshift/config"
fi

# Re-read config with defaults
NOTIFY_WEBHOOK="${NIGHTSHIFT_NOTIFY_WEBHOOK:-}"
NOTIFY_FAILURE_ONLY="${NIGHTSHIFT_NOTIFY_FAILURE_ONLY:-true}"
LOCK_TIMEOUT_MINUTES="${LOCK_TIMEOUT_MINUTES_CFG:-600}"

# ---- Resolve and load the agent adapter (opencode / claude / ...) ----
AGENT="${NIGHTSHIFT_AGENT:-${AGENT_CFG:-opencode}}"
AGENT_ADAPTER="$NIGHTSHIFT_FRAMEWORK/agents/$AGENT.sh"
if [ ! -f "$AGENT_ADAPTER" ]; then
    log "FATAL: Unknown agent '$AGENT'. No adapter at $AGENT_ADAPTER."
    exit 1
fi
# shellcheck source=/dev/null
source "$AGENT_ADAPTER"
log "Agent adapter loaded: $AGENT"

# ---- Step 1: Acquire exclusive lock (prevent concurrent runs) ----
mkdir -p "$PROJECT_DIR/.nightshift"

# Check for stale lock from a crashed process
if [ -f "$LOCK_FILE" ]; then
    LOCK_MTIME=$(stat -c %Y "$LOCK_FILE" 2>/dev/null || stat -f %m "$LOCK_FILE" 2>/dev/null || echo "")
    if [ -z "$LOCK_MTIME" ]; then
        log "WARNING: Cannot read lock file mtime. Skipping stale check (manual cleanup may be needed)."
    else
        LOCK_AGE_MINUTES=$(( ($(date +%s) - "$LOCK_MTIME") / 60 ))
        if [ "$LOCK_AGE_MINUTES" -gt "$LOCK_TIMEOUT_MINUTES" ]; then
            log "WARNING: Stale lock detected (age: ${LOCK_AGE_MINUTES}min > ${LOCK_TIMEOUT_MINUTES}min). Removing."
            rm -f "$LOCK_FILE"
            notify "Nightshift 陈旧锁清理" "锁文件 ${LOCK_AGE_MINUTES} 分钟未更新，已自动清理" "warning"
        else
            log "Lock file exists but age ${LOCK_AGE_MINUTES}min < ${LOCK_TIMEOUT_MINUTES}min threshold."
        fi
    fi
fi

LOCK_FD=200
eval "exec ${LOCK_FD}>\"$LOCK_FILE\"" 2>/dev/null || {
    log "FATAL: Cannot create lock file at $LOCK_FILE"
    notify "Nightshift 启动失败" "无法创建锁文件: $LOCK_FILE" "failure"
    exit 1
}

if ! flock -n "$LOCK_FD"; then
    log "SKIP: Another nightshift session is already running for this project (lock held)."
    log "If you are sure no session is running, remove $LOCK_FILE manually."
    notify "Nightshift 跳过" "另一个会话正在运行: $(basename "$PROJECT_DIR")" "warning"
    exit 2
fi

# Write PID to lock file for debugging
echo "PID=$$ STARTED=$(date '+%Y-%m-%d %H:%M:%S')" >&${LOCK_FD}

# Cleanup lock on exit
trap 'flock -u '"$LOCK_FD"' 2>/dev/null; rm -f "$LOCK_FILE"' EXIT

# ---- Step 2: Crash recovery — detect and handle unfinished state ----
SESSION_BRANCH=""
ROLLBACK_TAG=""

if [ -d "$PROJECT_DIR/.git" ]; then
    (
        cd "$PROJECT_DIR"

        # Check for uncommitted changes from a previous crashed session
        UNCOMMITTED_BEFORE=$(git status --porcelain 2>/dev/null || true)
        if [ -n "$UNCOMMITTED_BEFORE" ]; then
            log "WARNING: Uncommitted changes detected from a previous session. Stashing for safety."
            STASH_MSG="nightshift-crash-recovery-$(date +%Y%m%d-%H%M%S)"
            git stash push -m "$STASH_MSG" 2>/dev/null || {
                log "WARNING: Could not stash changes. Proceeding with caution — workspace is dirty."
            }
            log "Changes stashed: $STASH_MSG (recover with: git stash list && git stash pop)"
            notify "Nightshift 崩溃恢复" "检测到未提交改动已 stash: $STASH_MSG" "warning"
        fi

        # Check for leftover nightshift branches from crashed sessions
        LEFTOVER_BRANCHES=$(git branch --list 'nightshift/*' 2>/dev/null | sed 's/^[* ]*//' || true)
        if [ -n "$LEFTOVER_BRANCHES" ]; then
            log "WARNING: Leftover nightshift branches found from previous sessions:"
            log "$LEFTOVER_BRANCHES"
            log "These will be preserved. You can merge or delete them manually."
        fi
    )
fi

# ---- Step 3: Create rollback tag ----
if [ -d "$PROJECT_DIR/.git" ]; then
    ROLLBACK_TAG="nightshift-rollback-$(date +%Y%m%d-%H%M%S)"
    if ( cd "$PROJECT_DIR" && git tag "$ROLLBACK_TAG" 2>/dev/null ); then
        log "Rollback tag created: $ROLLBACK_TAG"
        log "To rollback: git reset --hard $ROLLBACK_TAG"
    else
        log "Note: Could not create rollback tag (no commits yet or tag exists)."
        ROLLBACK_TAG=""
    fi
fi

# ---- Step 3b: Safety snapshot of .git (recoverable even if agent deletes .git) ----
if [ -d "$PROJECT_DIR/.git" ]; then
    if ( cd "$PROJECT_DIR" && git bundle create "$PROJECT_DIR/.nightshift/safety.bundle" --all 2>/dev/null ); then
        log "Safety git bundle created: .nightshift/safety.bundle"
        log "Recover with: git clone .nightshift/safety.bundle /tmp/recover && cd /tmp/recover && git checkout -b <branch>"
    else
        log "Note: Could not create safety git bundle (best-effort, continuing)."
    fi
fi

# ---- Step 4: Pre-flight environment checks ----
log "Running pre-flight environment checks..."

PREFLIGHT_OK=true
PREFLIGHT_ISSUES=""

# 4a. Check the configured agent is available
if ! agent_check; then
    log "FATAL: $AGENT not found in PATH."
    PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}$AGENT 未安装; "
    PREFLIGHT_OK=false
fi

# 4b. Check git is available
if ! command -v git &>/dev/null; then
    log "FATAL: git not found in PATH."
    PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}git 未安装; "
    PREFLIGHT_OK=false
fi

# 4c. Check project has dependencies installed (detect tech stack)
if [ -f "$PROJECT_DIR/package.json" ]; then
    if [ ! -d "$PROJECT_DIR/node_modules" ]; then
        log "Pre-flight: node_modules missing. Running npm install..."
        ( cd "$PROJECT_DIR" && npm install 2>&1 | tee -a "$LOG_FILE" ) || {
            log "WARNING: npm install failed. Tests may fail."
            PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}npm install 失败; "
        }
        log "npm install completed."
    else
        log "Pre-flight: node_modules exists."
    fi
elif [ -f "$PROJECT_DIR/go.mod" ]; then
    log "Pre-flight: Go project detected."
    # Check Go is available
    if ! command -v go &>/dev/null; then
        log "WARNING: go not found in PATH. Build/tests will fail — ensure Go 1.22+ is installed."
        PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}go 未安装; "
    fi
    # Check for vendor directory (offline dependency mode)
    if [ -d "$PROJECT_DIR/vendor" ]; then
        log "Pre-flight: vendor/ detected — offline dependency mode. Setting GOFLAGS=-mod=vendor."
        export GOFLAGS="-mod=vendor"
        # Verify vendor/modules.txt matches go.mod (warn if mismatched)
        if [ -f "$PROJECT_DIR/vendor/modules.txt" ]; then
            log "Pre-flight: vendor/modules.txt exists, vendor mode ready."
        else
            log "WARNING: vendor/modules.txt missing. Run 'go mod vendor' on the online machine."
        fi
    else
        log "Pre-flight: No vendor/ directory. Attempting best-effort 'go mod download' (online mode, 120s timeout)..."
        ( cd "$PROJECT_DIR" && timeout 120 go mod download 2>&1 | tee -a "$LOG_FILE" ) || {
            log "WARNING: go mod download failed or timed out. Expected in offline environments — ensure vendor/ is present."
            PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}go mod download 失败; "
        }
        log "go mod download check done (best-effort)."
    fi
    # Check for pending dependency requests
    if [ -f "$PROJECT_DIR/.nightshift/deps-needed.txt" ]; then
        DEPS_COUNT=$(wc -l < "$PROJECT_DIR/.nightshift/deps-needed.txt" 2>/dev/null || echo "0")
        if [ "$DEPS_COUNT" -gt 0 ]; then
            log "WARNING: $DEPS_COUNT pending dependency requests in .nightshift/deps-needed.txt. Download on online machine and run 'go mod vendor'."
            notify "Nightshift 缺少依赖" "有 $DEPS_COUNT 个待下载的依赖包，请导出 .nightshift/deps-needed.txt 后在联网机下载" "warning"
        fi
    fi
    # Check for Monorepo structure
    if grep -q 'Monorepo' "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null; then
        log "Pre-flight: Monorepo project detected."
        APP_COUNT=$(ls -d "$PROJECT_DIR/cmd"/*/main.go 2>/dev/null | wc -l || echo "0")
        if [ "$APP_COUNT" -ge 2 ]; then
            log "Pre-flight: $APP_COUNT apps found under cmd/"
            # Verify all main.go compile
            if command -v go &>/dev/null; then
                for app_main in "$PROJECT_DIR/cmd"/*/main.go; do
                    app_dir=$(dirname "$app_main")
                    app_name=$(basename "$app_dir")
                    if ( cd "$PROJECT_DIR" && go build -o /dev/null "./$app_dir" 2>/dev/null ); then
                        log "Pre-flight: $app_name build OK"
                    else
                        log "WARNING: $app_name build failed"
                        PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}app $app_name 构建失败; "
                    fi
                done
            fi
        else
            log "Pre-flight: Monorepo declared but only $APP_COUNT main.go found. Agent will handle."
        fi
    fi
elif [ -f "$PROJECT_DIR/requirements.txt" ] || [ -f "$PROJECT_DIR/pyproject.toml" ]; then
    log "Pre-flight: Python project detected."
    if [ ! -d "$PROJECT_DIR/.venv" ] && [ ! -d "$PROJECT_DIR/venv" ]; then
        log "WARNING: No virtual environment found. Tests may use system Python."
    fi
elif [ -f "$PROJECT_DIR/Cargo.toml" ]; then
    log "Pre-flight: Rust project detected."
    if ! command -v cargo &>/dev/null; then
        log "WARNING: cargo not found in PATH."
        PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}cargo 未安装; "
    fi
fi

# 4d. Check database connectivity (if DATABASE_URL is set)
if [ -n "${DATABASE_URL:-}" ]; then
    log "Pre-flight: DATABASE_URL is set. Checking connectivity..."
    # Try a simple connection check (works for postgres and mysql)
    DB_TYPE=""
    case "$DATABASE_URL" in
        postgres://*|postgresql://*) DB_TYPE="postgres" ;;
        mysql://*) DB_TYPE="mysql" ;;
    esac
    if [ -n "$DB_TYPE" ]; then
        if command -v psql &>/dev/null && [ "$DB_TYPE" = "postgres" ]; then
            psql "$DATABASE_URL" -c "SELECT 1" &>/dev/null && log "PostgreSQL connection OK." || {
                log "WARNING: PostgreSQL connection failed. DB-dependent tests will fail."
                PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}数据库连接失败; "
            }
        elif command -v mysql &>/dev/null && [ "$DB_TYPE" = "mysql" ]; then
            mysql "$DATABASE_URL" -e "SELECT 1" &>/dev/null && log "MySQL connection OK." || {
                log "WARNING: MySQL connection failed."
                PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}数据库连接失败; "
            }
        else
            log "DB client tool not found, skipping connectivity check."
        fi
    fi
else
    log "Pre-flight: No DATABASE_URL set. Skipping DB check."
fi

# 4e. Check NIGHTSHIFT.md is properly filled in
if [ -f "$PROJECT_DIR/NIGHTSHIFT.md" ]; then
    if grep -q '\[项目名称\]' "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null; then
        log "WARNING: NIGHTSHIFT.md still contains template placeholder '[项目名称]'. Agent may not understand the project's purpose."
        PREFLIGHT_ISSUES="${PREFLIGHT_ISSUES}NIGHTSHIFT.md 未填写项目名称和总体目标; "
    fi
    if grep -q '\[用一句话描述' "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null; then
        log "WARNING: NIGHTSHIFT.md still contains template placeholder for '总体目标'. Please fill in."
    fi
fi

if [ "$PREFLIGHT_OK" = true ]; then
    log "Pre-flight checks passed."
else
    log "Pre-flight checks found issues: $PREFLIGHT_ISSUES"
    log "Proceeding anyway — $AGENT will handle failures in-session."
fi

# ---- Step 5: Build the agent prompt ----
MAIN_PROMPT=$(cat "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md")

# Replace duration placeholder
MAIN_PROMPT="${MAIN_PROMPT//\[DURATION\]/$DURATION_MINUTES minutes}"

# Build session-unique identifiers (supports multiple sessions per day)
TODAY=$(date +%Y-%m-%d)
SESSION_TIME=$(date +%H%M)
SESSION_ID="ns-$(date +%Y%m%d-%H%M%S)"
SESSION_BRANCH="nightshift/${TODAY}-${SESSION_TIME}"
REPORT_FILE="${TODAY}-${SESSION_TIME}"

FULL_PROMPT=$(cat <<PROMPT
$MAIN_PROMPT

## SESSION INFO
- Session ID: $SESSION_ID
- Today's date: $TODAY
- Session time: ${SESSION_TIME}
- Time budget: ${DURATION_MINUTES} minutes
- Start timestamp (Unix): $START_TIME
- Start timestamp (ISO): $START_TIMESTAMP
- Project directory: $PROJECT_DIR
- Nightshift framework path: $NIGHTSHIFT_FRAMEWORK
- Rollback tag: ${ROLLBACK_TAG:-none}
- Agent: $AGENT
- Sub-agent tool: `$(agent_subagent_tool)`

## SESSION-SPECIFIC INSTRUCTIONS
Today is a new session. Follow the WORKFLOW described above starting from Phase 1 (STARTUP SEQUENCE).

Your session branch name is: ${SESSION_BRANCH}
Your daily report file is: reports/${REPORT_FILE}.md
Your review report file is: reports/review-${REPORT_FILE}.md

Before you start working, make sure you have read and understood:
1. $PROJECT_DIR/NIGHTSHIFT.md (your mission file)
2. The current codebase state via git log and directory listing

Do NOT ask me questions. Work autonomously and document decisions in the daily report.
PROMPT
)

# ---- Step 6: Launch the agent with timeout ----
log "Launching $AGENT (session: $SESSION_ID, branch: $SESSION_BRANCH)..."

cd "$PROJECT_DIR"

# Calculate timeout: duration + 15 min grace period, converted to seconds
TIMEOUT_SECONDS=$(( DURATION_MINUTES * 60 + 900 ))

log "Timeout set to ${TIMEOUT_SECONDS}s (duration + 15min grace)"

# Run the configured agent; permissions are handled by the agent adapter.
set +e
agent_run "$FULL_PROMPT" "$PROJECT_DIR" "$MODEL" "$TIMEOUT_SECONDS" 2>&1 | tee -a "$LOG_FILE"

EXIT_CODE=${PIPESTATUS[0]}
set -e

# Distinguish timeout from other failures
if [ "$EXIT_CODE" -eq 124 ]; then
    log "WARNING: $AGENT was terminated by timeout (${TIMEOUT_SECONDS}s)."
    notify "Nightshift 超时" "$AGENT 超时被终止 (${TIMEOUT_SECONDS}s)" "warning"
elif [ "$EXIT_CODE" -ne 0 ]; then
    log "ERROR: $AGENT exited with code: $EXIT_CODE"
    notify "Nightshift 异常退出" "$AGENT 退出码: $EXIT_CODE" "failure"
else
    log "$AGENT exited normally."
fi

# ---- Step 7: Post-session checks ----
POST_SESSION_ISSUES=""

if [ -d "$PROJECT_DIR/.git" ]; then

    # Check for uncommitted changes
    UNCOMMITTED=$(git status --porcelain 2>/dev/null || true)
    if [ -n "$UNCOMMITTED" ]; then
        log "WARNING: Uncommitted changes detected after session:"
        log "$UNCOMMITTED"
        POST_SESSION_ISSUES="${POST_SESSION_ISSUES}有未提交的改动; "
        # Stash uncommitted changes for human review (safer than auto-commit)
        STASH_MSG="nightshift-uncommitted-${SESSION_ID}"
        if git stash push -m "$STASH_MSG" 2>/dev/null; then
            log "Uncommitted changes stashed: $STASH_MSG (recover with: git stash pop)"
        else
            # Fallback: auto-commit only if stash fails (prevent data loss)
            log "WARNING: Stash failed. Auto-committing to prevent data loss."
            git add -A 2>/dev/null || true
            git commit -m "nightshift: auto-commit uncommitted changes (session $SESSION_ID)" 2>/dev/null || true
        fi
    fi

    # Detect default branch (used for both merge and push)
    DEFAULT_BRANCH=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|^refs/remotes/origin/||' || echo "")
    if [ -z "$DEFAULT_BRANCH" ]; then
        for candidate in main master develop trunk; do
            if git show-ref --verify --quiet "refs/heads/${candidate}" 2>/dev/null; then
                DEFAULT_BRANCH="$candidate"
                break
            fi
        done
    fi

    # Merge session branch back if it exists
    if git show-ref --verify --quiet "refs/heads/${SESSION_BRANCH}" 2>/dev/null; then
        if [ -z "$DEFAULT_BRANCH" ]; then
            log "WARNING: Cannot detect default branch. Skipping merge."
        else
            log "Merging session branch ${SESSION_BRANCH} back to ${DEFAULT_BRANCH}..."

            # Ensure we're on the default branch
            git checkout "$DEFAULT_BRANCH" 2>/dev/null || true

            # Try to merge
            if git merge --no-ff "$SESSION_BRANCH" -m "nightshift: merge session $SESSION_ID" 2>/dev/null; then
            log "Session branch merged successfully."

            # Run tests on main after merge to verify (detect tech stack)
            if [ -f "package.json" ]; then
                npm test 2>&1 | tail -5 | tee -a "$LOG_FILE" || log "WARNING: Post-merge tests failed on main."
            elif [ -f "go.mod" ]; then
                go test ./... 2>&1 | tail -5 | tee -a "$LOG_FILE" || log "WARNING: Post-merge tests failed on main."
            elif [ -f "pyproject.toml" ] || [ -f "pytest.ini" ]; then
                python3 -m pytest 2>&1 | tail -5 | tee -a "$LOG_FILE" || log "WARNING: Post-merge tests failed on main."
            elif [ -f "Cargo.toml" ]; then
                cargo test 2>&1 | tail -5 | tee -a "$LOG_FILE" || log "WARNING: Post-merge tests failed on main."
            fi

            # Tag the merged state
            MERGE_TAG="nightshift-${TODAY}-${SESSION_TIME}"
            git tag "$MERGE_TAG" 2>/dev/null && log "Merge tagged: $MERGE_TAG"

            # Delete the session branch after successful merge
            git branch -d "$SESSION_BRANCH" 2>/dev/null || true
        else
            log "WARNING: Merge conflict detected. Session branch ${SESSION_BRANCH} preserved for manual resolution."
            git merge --abort 2>/dev/null || true
            POST_SESSION_ISSUES="${POST_SESSION_ISSUES}分支合并冲突，需手动处理 (${SESSION_BRANCH}); "
        fi
    fi
else
    log "Note: Session branch ${SESSION_BRANCH} not found ($AGENT may have already merged and deleted it)."
    fi

    # Push to remote (try regardless of who merged — agent or nightly.sh)
    if [ -n "${DEFAULT_BRANCH:-}" ] && command -v git &>/dev/null; then
        git push origin "$DEFAULT_BRANCH" 2>/dev/null && log "Pushed to origin/${DEFAULT_BRANCH}" || log "WARNING: git push failed (check network/remote)"
        git push origin --tags 2>/dev/null || true
    fi

fi

# Check if report was generated
if [ -f "$PROJECT_DIR/reports/${REPORT_FILE}.md" ]; then
    log "Daily report generated: reports/${REPORT_FILE}.md"
else
    log "WARNING: No daily report found at reports/${REPORT_FILE}.md"
    POST_SESSION_ISSUES="${POST_SESSION_ISSUES}未生成日报; "
fi

# Calculate elapsed time
END_TIME=$(date +%s)
ELAPSED_SECONDS=$(( END_TIME - START_TIME ))
ELAPSED_MINUTES=$(( ELAPSED_SECONDS / 60 ))

log "=== Nightshift session ended ==="
log "Session: $SESSION_ID"
log "Elapsed: ${ELAPSED_MINUTES} minutes (${ELAPSED_SECONDS}s)"
log "Exit code: $EXIT_CODE"
log "Rollback tag: ${ROLLBACK_TAG:-none}"
log "Log file: $LOG_FILE"

# ---- Step 8: Final notification ----
if [ "$EXIT_CODE" -eq 0 ] && [ -z "$POST_SESSION_ISSUES" ]; then
    if [ "$NOTIFY_FAILURE_ONLY" != "true" ]; then
        notify "Nightshift 完成" "会话完成，耗时 ${ELAPSED_MINUTES} 分钟" "success"
    else
        log "[NOTIFY] Skipped success notification (NOTIFY_FAILURE_ONLY=true)"
    fi
elif [ "$EXIT_CODE" -eq 0 ] && [ -n "$POST_SESSION_ISSUES" ]; then
    notify "Nightshift 完成（有告警）" "耗时 ${ELAPSED_MINUTES} 分钟，问题: ${POST_SESSION_ISSUES}" "warning"
else
    notify "Nightshift 失败" "退出码 $EXIT_CODE，耗时 ${ELAPSED_MINUTES} 分钟，问题: ${POST_SESSION_ISSUES}" "failure"
fi

exit $EXIT_CODE
