# Daemon Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add daemon mode to Nightshift — a `nightshift-daemon` bash script that runs opencode in a continuous loop with CLI control via file-based IPC.

**Architecture:** Two new bash scripts (`nightshift` CLI, `nightshift-daemon` loop) + one prompt update (`main-session.md` DAEMON MODE section). No new binaries, no new languages. Daemon and cron modes share the same flock lock, are mutually exclusive, and reuse all existing pre-flight, crash recovery, and merge logic.

**Tech Stack:** Bash, opencode CLI, git, flock

**Spec:** `docs/superpowers/specs/2026-07-08-daemon-mode-design.md`

---

## File Structure Mapping

| File | Action | Responsibility |
|------|--------|---------------|
| `nightshift-daemon` | **Create** | Daemon loop: pre-flight, lock, command scan, opencode loop, merge+cleanup on stop |
| `nightshift` | **Create** | CLI: subcommand dispatch (start/stop/pause/resume/adjust/status/decisions) |
| `prompts/main-session.md` | **Modify** | Append DAEMON MODE section — single-task execution, decisions logging, commit format |
| `init-project.sh` | **Modify** | Create `commands/`, `commands/processed/`, `decisions/` dirs; add daemon config entries |
| `README.md` | **Modify** | Document daemon mode usage, CLI commands, cron vs daemon comparison |

---

### Task 1: Update init-project.sh

**Files:**
- Modify: `init-project.sh:90-93` (config section), `init-project.sh:30` (mkdir commands)

- [ ] **Step 1: Add daemon directory creation**

In `init-project.sh`, after line 30 (`mkdir -p reports`), add:

```bash
# Daemon mode directories
mkdir -p .nightshift/commands
mkdir -p .nightshift/commands/processed
mkdir -p .nightshift/decisions
```

- [ ] **Step 2: Add daemon config entries to .nightshift/config template**

In `init-project.sh`, in the cat heredoc that creates `.nightshift/config`, after `LOCK_TIMEOUT_MINUTES=600`, add:

```bash
# Daemon mode settings
# Default behavior when current phase is complete: active (auto-decompose next) or idle (wait)
DAEMON_DEFAULT_MODE=active

# Run full quality check (tests+build+lint+review) every N completed tasks
QUALITY_INTERVAL=5

# Max concurrent sub-agents (default 1 = serial, for low-concurrency model servers)
MAX_PARALLEL_SUBAGENTS=1
```

- [ ] **Step 3: Verify init-project.sh still runs**

Run: `bash init-project.sh /tmp/test-nightshift-daemon-init`
Expected: Creates test project with `.nightshift/commands/`, `.nightshift/commands/processed/`, `.nightshift/decisions/` directories and config file with daemon entries.

- [ ] **Step 4: Commit**

```bash
git add init-project.sh
git commit -m "feat: add daemon directories and config to init-project.sh

- Decision: daemon uses commands/ for CLI→daemon IPC, decisions/ for agent decision logging
- Files: init-project.sh (modified)
- Next: create nightshift-daemon and nightshift scripts"
```

---

### Task 2: Create nightshift CLI Script

**Files:**
- Create: `nightshift`

- [ ] **Step 1: Create the CLI script**

Write `nightshift` (no extension, at framework root next to `nightly.sh`):

```bash
#!/bin/bash
# nightshift - CLI control tool for Nightshift daemon mode
# Usage: nightshift <command> <project-dir> [args...]
# Environment: Linux

set -euo pipefail

NIGHTSHIFT_FRAMEWORK="$(dirname "$(readlink -f "$0")")"

usage() {
    cat <<EOF
Usage: nightshift <command> <project-dir> [args...]

Commands:
  daemon start <dir> [--mode active|idle] [--budget Nm]
                    Start daemon (continuous mode)
  daemon stop <dir>   Graceful stop after current task
  daemon pause <dir>  Pause after current task
  daemon resume <dir> Resume from pause

  adjust <dir> <msg>  Send guidance to agent

  status <dir>        Show current daemon status
  decisions <dir>     List agent decision log
  decisions <dir> --last N   Show last N decisions

Examples:
  nightshift daemon start /data/projects/my-app
  nightshift daemon start /data/projects/my-app --mode idle --budget 480m
  nightshift adjust /data/projects/my-app "优先做日志模块"
  nightshift status /data/projects/my-app --watch
EOF
    exit 0
}

[ $# -lt 2 ] && usage

COMMAND="$1"
PROJECT_DIR="$2"
shift 2

write_command() {
    local cmd="$1"
    local timestamp
    timestamp="$(date -u +%FT%TZ)"
    local cmdfile="$PROJECT_DIR/.nightshift/commands/cmd-$(date +%s%N).json"

    mkdir -p "$PROJECT_DIR/.nightshift/commands"

    case "$cmd" in
        stop|pause|resume)
            echo "{\"command\":\"$cmd\",\"timestamp\":\"$timestamp\"}" > "$cmdfile"
            ;;
        adjust)
            local msg="$2"
            echo "{\"command\":\"adjust\",\"timestamp\":\"$timestamp\",\"message\":\"$msg\"}" > "$cmdfile"
            ;;
    esac
    echo "已发送 $cmd 命令到 $PROJECT_DIR"
}

daemon_alive() {
    if [ ! -f "$PROJECT_DIR/.nightshift/daemon.lock" ]; then
        return 1
    fi
    local daemon_pid
    daemon_pid=$(cat "$PROJECT_DIR/.nightshift/daemon.lock" 2>/dev/null | grep -oP 'PID=\K\d+' || echo "")
    if [ -z "$daemon_pid" ]; then
        return 1
    fi
    kill -0 "$daemon_pid" 2>/dev/null
}

show_status() {
    local status_file="$PROJECT_DIR/.nightshift/status.json"
    if [ ! -f "$status_file" ]; then
        echo "状态: 无状态文件（daemon 未运行或尚未写入）"
        return
    fi

    local state task_name task_step completed total elapsed errors
    state=$(grep -oP '"state"\s*:\s*"\K[^"]+' "$status_file" 2>/dev/null || echo "未知")
    task_name=$(grep -oP '"name"\s*:\s*"\K[^"]+' "$status_file" 2>/dev/null || echo "-")
    task_step=$(grep -oP '"step"\s*:\s*"\K[^"]+' "$status_file" 2>/dev/null || echo "-")
    completed=$(grep -oP '"tasks_completed"\s*:\s*\K\d+' "$status_file" 2>/dev/null || echo "0")
    total=$(grep -oP '"tasks_total"\s*:\s*\K\d+' "$status_file" 2>/dev/null || echo "0")
    elapsed=$(grep -oP '"elapsed_minutes"\s*:\s*\K\d+' "$status_file" 2>/dev/null || echo "0")
    errors=$(grep -oP '"errors"\s*:\s*\K\d+' "$status_file" 2>/dev/null || echo "0")

    echo "状态:     $state"
    echo "当前任务: $task_name"
    echo "  步骤:   $task_step"
    echo "进度:     $completed/$total 任务完成"
    echo "耗时:     ${elapsed} 分钟"
    echo "错误:     $errors"
}

show_decisions() {
    local dec_dir="$PROJECT_DIR/.nightshift/decisions"
    if [ ! -d "$dec_dir" ] || [ -z "$(ls -A "$dec_dir" 2>/dev/null)" ]; then
        echo "无决策日志"
        return
    fi

    local limit=999
    for arg in "$@"; do
        if [ "$arg" = "--last" ]; then
            shift
            limit="${1:-10}"
            shift 2>/dev/null || true
        fi
    done

    ls -1t "$dec_dir"/dec-*.json 2>/dev/null | head -n "$limit" | while read -r f; do
        local id dtype summary
        id=$(grep -oP '"id"\s*:\s*"\K[^"]+' "$f" 2>/dev/null || basename "$f")
        dtype=$(grep -oP '"type"\s*:\s*"\K[^"]+' "$f" 2>/dev/null || echo "?")
        summary=$(grep -oP '"summary"\s*:\s*"\K[^"]+' "$f" 2>/dev/null || echo "无摘要")
        printf "  %-30s %-20s %s\n" "$id" "$dtype" "$summary"
    done
}

case "$COMMAND" in
    daemon)
        SUB="${1:-}"
        shift 2>/dev/null || true
        case "$SUB" in
            start)
                if daemon_alive; then
                    echo "错误: daemon 已在运行。先执行 nightshift daemon stop"
                    exit 1
                fi
                local daemon_opts=""
                while [ $# -gt 0 ]; do
                    case "$1" in
                        --mode) daemon_opts="$daemon_opts --mode $2"; shift 2 ;;
                        --budget) daemon_opts="$daemon_opts --budget $2"; shift 2 ;;
                        *) shift ;;
                    esac
                done
                nohup bash "$NIGHTSHIFT_FRAMEWORK/nightshift-daemon" "$PROJECT_DIR" $daemon_opts \
                    > "$PROJECT_DIR/.nightshift/daemon.stdout.log" 2>&1 &
                echo "Daemon 已启动，PID: $!"
                echo "后台日志: $PROJECT_DIR/.nightshift/daemon.stdout.log"
                echo "查看状态: nightshift status $PROJECT_DIR"
                ;;
            stop)
                if ! daemon_alive; then
                    echo "错误: daemon 未在运行"
                    exit 1
                fi
                write_command stop
                ;;
            pause)
                if ! daemon_alive; then
                    echo "错误: daemon 未在运行"
                    exit 1
                fi
                write_command pause
                ;;
            resume)
                if ! daemon_alive; then
                    echo "错误: daemon 未在运行"
                    exit 1
                fi
                write_command resume
                ;;
            *)
                usage
                ;;
        esac
        ;;
    adjust)
        if ! daemon_alive; then
            echo "提示: daemon 未在运行。指令将被写入 NIGHTSHIFT.md 的「当前阶段」，下次 daemon 或 cron 启动时生效。"
            local msg="$*"
            local adjust_line="- [人工指令 $(date '+%Y-%m-%d %H:%M')] $msg"
            echo "" >> "$PROJECT_DIR/NIGHTSHIFT.md"
            echo "$adjust_line" >> "$PROJECT_DIR/NIGHTSHIFT.md"
            echo "已追加到 NIGHTSHIFT.md: $adjust_line"
            exit 0
        fi
        write_command adjust "$*"
        ;;
    status)
        local watch_mode=false
        for arg in "$@"; do
            [ "$arg" = "--watch" ] && watch_mode=true
        done
        if $watch_mode; then
            while true; do
                clear 2>/dev/null || true
                show_status
                echo ""
                echo "--- 每 5 秒刷新，Ctrl+C 退出 ---"
                sleep 5
            done
        else
            show_status
        fi
        ;;
    decisions)
        show_decisions "$@"
        ;;
    -h|--help|help)
        usage
        ;;
    *)
        usage
        ;;
esac
```

- [ ] **Step 2: Make it executable**

Run: `chmod +x nightshift`

- [ ] **Step 3: Test CLI help output**

Run: `bash nightshift --help`
Expected: Usage text displayed

- [ ] **Step 4: Commit**

```bash
git add nightshift
git commit -m "feat: add nightshift CLI control script

- Decision: bash-only CLI, all commands write JSON to .nightshift/commands/
- Files: nightshift (+)
- Next: create nightshift-daemon loop script"
```

---

### Task 3: Create nightshift-daemon Loop Script

**Files:**
- Create: `nightshift-daemon`

- [ ] **Step 1: Create the daemon script**

Write `nightshift-daemon` (no extension):

```bash
#!/bin/bash
# nightshift-daemon - Continuous autonomous development loop
# Usage: nightshift-daemon <project-dir> [--mode active|idle] [--budget Nm]
# Environment: Linux Ubuntu 24.04
#
# This script is invoked by the 'nightshift' CLI (daemon start).
# It runs opencode in a loop: each iteration does one task, then exits.
# Between iterations, the daemon checks for CLI commands and manages state.

set -euo pipefail

PROJECT_DIR="${1:-}"
if [ -z "$PROJECT_DIR" ]; then
    echo "Usage: nightshift-daemon <project-dir> [--mode active|idle] [--budget Nm]"
    exit 1
fi

PROJECT_DIR="$(readlink -f "$PROJECT_DIR")"
NIGHTSHIFT_FRAMEWORK="$(dirname "$(readlink -f "$0")")"
DAEMON_ID="ns-daemon-$(date +%Y%m%d-%H%M%S)"
DAEMON_BRANCH="ns-daemon-$(date +%Y%m%d-%H%M%S)"
START_TIME=$(date +%s)

# ---- Parse options ----
DAEMON_MODE="active"
TIME_BUDGET_MINUTES=""
while [ $# -gt 1 ]; do
    case "$2" in
        --mode) DAEMON_MODE="$3"; shift 2 ;;
        --budget) TIME_BUDGET_MINUTES="${3%m}"; shift 2 ;;
        *) shift ;;
    esac
done

# ---- Logging ----
DAEMON_LOG="$PROJECT_DIR/.nightshift/daemon.log"
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$DAEMON_LOG"
}

# ---- Config loading ----
load_config() {
    if [ -f "$PROJECT_DIR/.nightshift/config" ]; then
        QUALITY_INTERVAL=$(grep -E '^QUALITY_INTERVAL=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^QUALITY_INTERVAL=//' | tr -d '"' || echo "5")
        MAX_PARALLEL_SUBAGENTS=$(grep -E '^MAX_PARALLEL_SUBAGENTS=' "$PROJECT_DIR/.nightshift/config" 2>/dev/null | head -1 | sed 's/^MAX_PARALLEL_SUBAGENTS=//' | tr -d '"' || echo "1")
    else
        QUALITY_INTERVAL=5
        MAX_PARALLEL_SUBAGENTS=1
    fi
}

# ---- Status file ----
STATUS_FILE="$PROJECT_DIR/.nightshift/status.json"

write_status() {
    local state="$1"
    local task_name="${2:-}"
    local task_step="${3:-}"
    local tasks_completed="${4:-0}"
    local tasks_total="${5:-0}"
    local tasks_since_quality="${6:-0}"
    local errors="${7:-0}"
    local elapsed=$(( ($(date +%s) - START_TIME) / 60 ))

    local json="{\"project\":\"$(basename "$PROJECT_DIR")\",\"state\":\"$state\",\"daemon_pid\":$$,\"mode\":\"$DAEMON_MODE\",\"time_budget_minutes\":${TIME_BUDGET_MINUTES:-null},"
    if [ -n "$task_name" ]; then
        json="${json}\"current_task\":{\"name\":\"$task_name\",\"step\":\"$task_step\"},"
    else
        json="${json}\"current_task\":null,"
    fi
    json="${json}\"session\":{\"id\":\"$DAEMON_ID\",\"branch\":\"$DAEMON_BRANCH\",\"started\":\"$(date -u -d @$START_TIME +%FT%TZ 2>/dev/null || date -u +%FT%TZ)\",\"elapsed_minutes\":$elapsed},"
    json="${json}\"progress\":{\"tasks_completed\":$tasks_completed,\"tasks_total\":$tasks_total,\"tasks_since_last_quality\":$tasks_since_quality,\"quality_checks_passed\":0,\"errors\":$errors},"
    json="${json}\"sub_agents_active\":0,\"last_error\":null,\"last_updated\":\"$(date -u +%FT%TZ)\"}"

    echo "$json" > "$STATUS_FILE"
}

# ---- Pre-flight checks (reuse nightly.sh patterns) ----
run_preflight() {
    # Check critical tools
    if ! command -v opencode &>/dev/null; then
        log "FATAL: opencode not found in PATH."
        exit 1
    fi
    if ! command -v git &>/dev/null; then
        log "FATAL: git not found in PATH."
        exit 1
    fi

    # Ensure project exists
    if [ ! -d "$PROJECT_DIR" ]; then
        log "Project directory does not exist. Running init-project.sh..."
        bash "$NIGHTSHIFT_FRAMEWORK/init-project.sh" "$PROJECT_DIR"
    fi

    # Sync prompts
    mkdir -p "$PROJECT_DIR/.nightshift/prompts"
    cp "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md" "$PROJECT_DIR/.nightshift/prompts/main-session.md" 2>/dev/null || true
    cp "$NIGHTSHIFT_FRAMEWORK/prompts/code-review-agent.md" "$PROJECT_DIR/.nightshift/prompts/code-review-agent.md" 2>/dev/null || true

    # Ensure daemon directories
    mkdir -p "$PROJECT_DIR/.nightshift/commands"
    mkdir -p "$PROJECT_DIR/.nightshift/commands/processed"
    mkdir -p "$PROJECT_DIR/.nightshift/decisions"
    mkdir -p "$PROJECT_DIR/reports"
}

# ---- Lock management (uses same session.lock as cron) ----
LOCK_FILE="$PROJECT_DIR/.nightshift/session.lock"
DAEMON_LOCK_FILE="$PROJECT_DIR/.nightshift/daemon.lock"
LOCK_FD=200

acquire_lock() {
    # Stale lock cleanup
    if [ -f "$LOCK_FILE" ]; then
        LOCK_MTIME=$(stat -c %Y "$LOCK_FILE" 2>/dev/null || stat -f %m "$LOCK_FILE" 2>/dev/null || echo "")
        if [ -n "$LOCK_MTIME" ]; then
            LOCK_AGE=$(( ($(date +%s) - "$LOCK_MTIME") / 60 ))
            if [ "$LOCK_AGE" -gt 600 ]; then
                log "WARNING: Stale lock (age: ${LOCK_AGE}min). Removing."
                rm -f "$LOCK_FILE"
            fi
        fi
    fi

    eval "exec ${LOCK_FD}>\"$LOCK_FILE\"" 2>/dev/null || {
        log "FATAL: Cannot create lock file at $LOCK_FILE"
        exit 1
    }

    if ! flock -n "$LOCK_FD"; then
        log "SKIP: Another session is running (lock held)."
        exit 2
    fi

    # Write daemon PID for management
    echo "DAEMON_PID=$$ STARTED=$(date '+%Y-%m-%d %H:%M:%S')" >&${LOCK_FD}
    echo "$$" > "$DAEMON_LOCK_FILE"

    trap 'flock -u '"$LOCK_FD"' 2>/dev/null; rm -f "$LOCK_FILE" "$DAEMON_LOCK_FILE"' EXIT
}

# ---- Crash recovery ----
crash_recovery() {
    if [ ! -d "$PROJECT_DIR/.git" ]; then
        return
    fi
    (
        cd "$PROJECT_DIR"
        UNCOMMITTED=$(git status --porcelain 2>/dev/null || true)
        if [ -n "$UNCOMMITTED" ]; then
            log "WARNING: Uncommitted changes. Stashing."
            STASH_MSG="nightshift-daemon-recovery-$(date +%Y%m%d-%H%M%S)"
            git stash push -m "$STASH_MSG" 2>/dev/null || true
            log "Stashed: $STASH_MSG"
        fi
    )
}

# ---- Create session branch ----
create_session_branch() {
    if [ ! -d "$PROJECT_DIR/.git" ]; then
        return
    fi
    (
        cd "$PROJECT_DIR"
        # Read previous state
        if [ -f "$STATUS_FILE" ]; then
            PREV_STATE=$(grep -oP '"state"\s*:\s*"\K[^"]+' "$STATUS_FILE" 2>/dev/null || echo "running")
            if [ "$PREV_STATE" = "paused" ]; then
                DAEMON_STATE="paused"
                log "Resuming daemon in PAUSED state (from previous run). Send 'resume' to continue."
                write_status "paused"
                return
            fi
        fi
        DAEMON_STATE="running"
        git checkout -b "$DAEMON_BRANCH" 2>/dev/null || true
        log "Session branch: $DAEMON_BRANCH"
    )
}

# ---- Command processing ----
process_commands() {
    local cmd_dir="$PROJECT_DIR/.nightshift/commands"
    local processed_dir="$PROJECT_DIR/.nightshift/commands/processed"

    local files
    files=$(ls -1t "$cmd_dir"/cmd-*.json 2>/dev/null || true)
    if [ -z "$files" ]; then
        return
    fi

    for f in $files; do
        [ -f "$f" ] || continue
        local cmd
        cmd=$(grep -oP '"command"\s*:\s*"\K[^"]+' "$f" 2>/dev/null || echo "")
        log "Processing command: $cmd ($(basename "$f"))"

        case "$cmd" in
            stop)
                DAEMON_STATE="stopping"
                log "Received STOP. Will finish current task then exit."
                ;;
            pause)
                DAEMON_STATE="paused"
                log "Paused. Send 'resume' to continue."
                write_status "paused" "" "" "$TASKS_COMPLETED" "$TASKS_TOTAL" "$TASKS_SINCE_QUALITY" "$ERRORS"
                ;;
            resume)
                if [ "$DAEMON_STATE" = "paused" ]; then
                    DAEMON_STATE="running"
                    log "Resumed."
                    write_status "running" "" "" "$TASKS_COMPLETED" "$TASKS_TOTAL" "$TASKS_SINCE_QUALITY" "$ERRORS"
                fi
                ;;
            adjust)
                local msg
                msg=$(grep -oP '"message"\s*:\s*"\K[^"]+' "$f" 2>/dev/null || echo "")
                if [ -n "$msg" ]; then
                    local adjust_line="- [人工指令 $(date '+%Y-%m-%d %H:%M')] $msg"
                    # Append to NIGHTSHIFT.md current phase section
                    if [ -f "$PROJECT_DIR/NIGHTSHIFT.md" ]; then
                        local phase_line
                        phase_line=$(grep -n '当前阶段' "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null | head -1 | cut -d: -f1 || echo "")
                        if [ -n "$phase_line" ]; then
                            phase_line=$((phase_line + 2))
                            sed -i "${phase_line}i$adjust_line" "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null || echo "$adjust_line" >> "$PROJECT_DIR/NIGHTSHIFT.md"
                        else
                            echo "$adjust_line" >> "$PROJECT_DIR/NIGHTSHIFT.md"
                        fi
                    fi
                    log "Adjust command appended to NIGHTSHIFT.md: $msg"
                fi
                ;;
        esac

        # Move to processed
        mkdir -p "$processed_dir"
        mv "$f" "$processed_dir/" 2>/dev/null || true
    done
}

# ---- OpenCode invocation ----
call_opencode() {
    local quality_due="${1:-false}"
    local model_arg=""

    local prompt_text
    prompt_text=$(cat "$NIGHTSHIFT_FRAMEWORK/prompts/main-session.md")

    local full_prompt
    full_prompt=$(cat <<PROMPT
$prompt_text

## DAEMON MODE ACTIVE

You are running in daemon mode (continuous loop). The daemon invokes you repeatedly — each call is one step of work. After completing your step, exit. The daemon will call you again.

**Mode:** $DAEMON_MODE (active = auto-decompose next phase when done; idle = wait for human after current phase)
**Quality check due:** $quality_due
**Session branch:** $DAEMON_BRANCH
**Session ID:** $DAEMON_ID
**Daemon PID:** $$
**Time budget:** ${TIME_BUDGET_MINUTES:-none} minutes
**Remaining:** ${TIME_BUDGET_REMAINING:-none} minutes
**Max parallel sub-agents:** $MAX_PARALLEL_SUBAGENTS

## PHASE-SPECIFIC INSTRUCTIONS

When running in DAEMON MODE:
- You will be called repeatedly. Each call, do ONE thing and exit.
- Read NIGHTSHIFT.md first to understand current state and pending tasks.
- Process commands from .nightshift/commands/ ONLY if daemon didn't process them (adjust messages may appear in NIGHTSHIFT.md "当前阶段").
- ONE task per call. ONE commit per task. Then exit.
- If quality_due=true: run full tests + build + lint + code review, exit.
- If no pending tasks AND mode=active: decompose goals, write to 待办清单, record assumptions in .nightshift/decisions/, exit.
- If no pending tasks AND mode=idle: mark phase complete, exit.
- Commit format (MANDATORY in daemon mode):
  <type>: <concise summary>
  - Decision: <what choice and why>
  - Files: <files created/modified>
  - Next: <what should happen next>
- Git log to read: git log $DAEMON_BRANCH~1..HEAD --oneline (or recent 50 if >50 commits)
- Always check git diff specs/ for human spec changes before executing tasks.
- Update NIGHTSHIFT.md "上次中断点" before each task, clear after commit.
- Write assumption/decision logs to .nightshift/decisions/dec-<timestamp>.json (record, don't wait).
- Task granularity: one endpoint, one function, one bugfix per call. Never "implement user module".
- Max 1 sub-agent, serial only (MAX_PARALLEL_SUBAGENTS=1).
PROMPT
)

    log "Calling opencode..."

    set +e
    opencode run "$full_prompt" --dir "$PROJECT_DIR" 2>&1 | tee -a "$DAEMON_LOG"
    local exit_code=${PIPESTATUS[0]}
    set -e

    return $exit_code
}

# ---- Merge and cleanup on stop ----
do_cleanup() {
    log "Cleaning up daemon session..."

    if [ ! -d "$PROJECT_DIR/.git" ]; then
        return
    fi

    (
        cd "$PROJECT_DIR"

        # Stash uncommitted changes
        UNCOMMITTED=$(git status --porcelain 2>/dev/null || true)
        if [ -n "$UNCOMMITTED" ]; then
            STASH_MSG="nightshift-daemon-uncommitted-${DAEMON_ID}"
            git stash push -m "$STASH_MSG" 2>/dev/null || true
            log "Uncommitted changes stashed: $STASH_MSG"
        fi

        # Detect default branch
        DEFAULT_BRANCH=""
        for candidate in main master develop trunk; do
            if git show-ref --verify --quiet "refs/heads/${candidate}" 2>/dev/null; then
                DEFAULT_BRANCH="$candidate"
                break
            fi
        done

        # Merge daemon branch
        if [ -n "$DEFAULT_BRANCH" ] && git show-ref --verify --quiet "refs/heads/${DAEMON_BRANCH}" 2>/dev/null; then
            log "Merging $DAEMON_BRANCH to $DEFAULT_BRANCH..."
            git checkout "$DEFAULT_BRANCH" 2>/dev/null || true
            if git merge --no-ff "$DAEMON_BRANCH" -m "nightshift-daemon: merge session $DAEMON_ID" 2>/dev/null; then
                log "Merge successful."
                MERGE_TAG="ns-daemon-$(date +%Y%m%d-%H%M%S)"
                git tag "$MERGE_TAG" 2>/dev/null && log "Tagged: $MERGE_TAG"
                git branch -d "$DAEMON_BRANCH" 2>/dev/null || true
        # Push
        git push origin "$DEFAULT_BRANCH" 2>/dev/null || log "WARNING: git push failed"
        git push origin --tags 2>/dev/null || true
    else
        log "WARNING: Merge conflict. Branch $DAEMON_BRANCH preserved."
        git merge --abort 2>/dev/null || true
    fi
fi

# Generate final report
REPORT_FILE="$PROJECT_DIR/reports/${DAEMON_ID}.md"
COMMIT_COUNT=$(git rev-list --count "${DAEMON_BRANCH}~1..${DAEMON_BRANCH}" 2>/dev/null || echo "0")
DEC_COUNT=$(ls -1 "$PROJECT_DIR/.nightshift/decisions/" 2>/dev/null | wc -l || echo "0")
ELAPSED_FINAL=$(( ($(date +%s) - START_TIME) / 60 ))
cat > "$REPORT_FILE" <<REPORTEOF
# Daemon Session Report: $DAEMON_ID

**Session:** $DAEMON_ID
**Branch:** $DAEMON_BRANCH
**Started:** $(date -u -d @$START_TIME +%FT%TZ 2>/dev/null || echo "unknown")
**Ended:** $(date -u +%FT%TZ)
**Duration:** ${ELAPSED_FINAL} minutes
**Mode:** $DAEMON_MODE

## Summary
- Tasks completed: $TASKS_COMPLETED
- Commits: $COMMIT_COUNT
- Decisions logged: $DEC_COUNT
- Errors: $ERRORS
- Quality checks: $(( TASKS_COMPLETED / QUALITY_INTERVAL ))

## Final State
$(cat "$STATUS_FILE" 2>/dev/null | python3 -m json.tool 2>/dev/null || echo "Status file unavailable")

## Recent Decisions
$(ls -1t "$PROJECT_DIR/.nightshift/decisions/" 2>/dev/null | head -5 | while read -r f; do
    echo "- $(basename "$f"): $(grep -oP '"summary"\s*:\s*"\K[^"]+' "$PROJECT_DIR/.nightshift/decisions/$f" 2>/dev/null || echo "?")"
done)
REPORTEOF
log "Report generated: $REPORT_FILE"
    )
}

# ---- Quality check flag ----
needs_quality_check() {
    if [ "${TASKS_SINCE_QUALITY:-0}" -ge "$QUALITY_INTERVAL" ]; then
        return 0
    fi
    return 1
}

# ==================== MAIN ====================

log "=== Nightshift Daemon starting ($DAEMON_ID) ==="
log "Project: $PROJECT_DIR"
log "Mode: $DAEMON_MODE"
log "Time budget: ${TIME_BUDGET_MINUTES:-none}"
log "Quality interval: every $QUALITY_INTERVAL tasks"

run_preflight
load_config
acquire_lock
crash_recovery
create_session_branch

TASKS_COMPLETED=0
TASKS_TOTAL=0
TASKS_SINCE_QUALITY=0
ERRORS=0
DAEMON_STATE="${DAEMON_STATE:-running}"

write_status "$DAEMON_STATE" "" "" "$TASKS_COMPLETED" "$TASKS_TOTAL" "$TASKS_SINCE_QUALITY" "$ERRORS"

# ---- Main Loop ----
while true; do
    # A. Process commands
    process_commands

    # B. State check
    case "$DAEMON_STATE" in
        stopped)
            log "Daemon stopped."
            break
            ;;
        stopping)
            log "Stopping after current task completes..."
            do_cleanup
            write_status "idle"
            log "=== Daemon stopped ($DAEMON_ID) ==="
            exit 0
            ;;
        paused)
            sleep 30
            continue
            ;;
        idle)
            sleep 60
            continue
            ;;
    esac

    # C. Time budget check
    if [ -n "$TIME_BUDGET_MINUTES" ]; then
        ELAPSED=$(( ($(date +%s) - START_TIME) / 60 ))
        TIME_BUDGET_REMAINING=$(( TIME_BUDGET_MINUTES - ELAPSED ))
        if [ "${TIME_BUDGET_REMAINING:-0}" -le 0 ]; then
            log "Time budget exhausted. Stopping."
            DAEMON_STATE="stopping"
            continue
        fi
    else
        TIME_BUDGET_REMAINING=""
    fi

    # D. Determine quality flag
    QUALITY_DUE="false"
    if needs_quality_check; then
        QUALITY_DUE="true"
        log "Quality check triggered (${TASKS_SINCE_QUALITY} tasks since last check, interval=$QUALITY_INTERVAL)"
    fi

    # E. Call opencode
    log "--- Invoking opencode (quality=$QUALITY_DUE) ---"
    call_opencode "$QUALITY_DUE" || {
        log "ERROR: opencode exited with non-zero code. Retrying once..."
        sleep 5
        call_opencode "$QUALITY_DUE" || {
            ERRORS=$((ERRORS + 1))
            log "ERROR: Retry failed. Recording error and continuing."
            # Write error decision log
            DEC_FILE="$PROJECT_DIR/.nightshift/decisions/dec-$(date +%Y%m%d%H%M%S).json"
            cat > "$DEC_FILE" <<DECEOF
{"id":"dec-$(date +%Y%m%d%H%M%S)","type":"error","summary":"opencode 调用连续两次失败","detail":"Daemon PID=$$, iteration with quality=$QUALITY_DUE","timestamp":"$(date -u +%FT%TZ)"}
DECEOF
        }
    }

    # F. Update counters
    if [ "$QUALITY_DUE" = "true" ]; then
        TASKS_SINCE_QUALITY=0
    else
        TASKS_SINCE_QUALITY=$((TASKS_SINCE_QUALITY + 1))
        TASKS_COMPLETED=$((TASKS_COMPLETED + 1))
    fi

    # G. Update status
    write_status "$DAEMON_STATE" "" "" "$TASKS_COMPLETED" "$TASKS_TOTAL" "$TASKS_SINCE_QUALITY" "$ERRORS"

    # H. Check if idle after opencode exit (mode=idle, all done)
    if [ "$DAEMON_MODE" = "idle" ]; then
        if grep -q '当前阶段.*完成' "$PROJECT_DIR/NIGHTSHIFT.md" 2>/dev/null; then
            DAEMON_STATE="idle"
            log "Phase complete (idle mode). Waiting for human input."
            write_status "idle" "" "" "$TASKS_COMPLETED" "$TASKS_TOTAL" "$TASKS_SINCE_QUALITY" "$ERRORS"
            continue
        fi
    fi

done

log "=== Daemon loop exited ($DAEMON_ID) ==="
exit 0
```

- [ ] **Step 2: Make executable**

Run: `chmod +x nightshift-daemon`

- [ ] **Step 3: Test dry-run (should fail with usage on missing dir)**

Run: `bash nightshift-daemon`
Expected: Usage text displayed

- [ ] **Step 4: Commit**

```bash
git add nightshift-daemon
git commit -m "feat: add nightshift-daemon continuous loop script

- Decision: thin bash loop, all intelligence in opencode prompt.
  Command processing, quality interval tracking, time budget, pause/resume/stop.
- Files: nightshift-daemon (+)
- Next: update main-session.md with DAEMON MODE section"
```

---

### Task 4: Update main-session.md with DAEMON MODE

**Files:**
- Modify: `prompts/main-session.md` (append after line 546)

- [ ] **Step 1: Append DAEMON MODE section to main-session.md**

Append after the last line of `prompts/main-session.md`:

```markdown

## DAEMON MODE

When running in daemon mode (triggered by `nightshift-daemon`), the daemon invokes you repeatedly. Each invocation is one atomic step. After your step, exit — the daemon will call you again.

**This mode uses the same spec files, NIGHTSHIFT.md, and git workflow as cron mode. The difference is you do one focused thing per call instead of a multi-hour session.**

### Core Loop

1. **Read state.** Read NIGHTSHIFT.md: "当前阶段", "待办清单", "上次中断点". Run `git diff HEAD~1 -- specs/` to detect human spec changes. Run `git log <DAEMON_BRANCH>~1..HEAD --oneline` (limit 50 if >50) to understand what happened recently.

2. **Check for quality flag.** If the daemon sets `QUALITY_DUE=true` in your session info, skip task execution and go to the QUALITY ITERATION section below.

3. **Decide what to do:**

   If NIGHTSHIFT.md "待办清单" has uncompleted items:
     → Pick the next ready task. Execute ONE task with TDD. Commit. Update NIGHTSHIFT.md. Exit.

   If "待办清单" is empty AND "当前阶段" items are not complete:
     → Decompose "当前阶段" into subtasks. Write them to "待办清单". If any subtask lacks specs:
       draft missing specs into specs/, record decisions in .nightshift/decisions/dec-<timestamp>.json.
       Do NOT wait for human approval. Exit.

   If "待办清单" is empty AND "当前阶段" is complete AND mode is "active":
     → Read "总体目标". Decompose next phase into subtasks. Update "当前阶段". Write to "待办清单".
       Same rules for missing specs. Record decisions. Exit.

   If "待办清单" is empty AND "当前阶段" is complete AND mode is "idle":
     → Mark "当前阶段" as done in NIGHTSHIFT.md. Write status: complete. Exit (daemon will go idle).

   If NIGHTSHIFT.md "上次中断点" is non-empty:
     → This task was interrupted. Resume or clean up. See CRASH RECOVERY (same as cron mode).

4. **Execute one task.** Standard TDD flow:
   - Write a failing test first
   - Confirm it fails
   - Write minimal implementation
   - Confirm test passes
   - Refactor if needed
   - Run build to verify compilation
   - Commit with daemon-mode commit format (see below)
   - Mark task as [x] in NIGHTSHIFT.md, clear "上次中断点"
   - Exit

### Task Granularity (Mandatory in Daemon Mode)

One task = one opencode call = one commit. Hard constraints:

✅ Allowed: "Implement POST /api/auth/register endpoint"
✅ Allowed: "Add avatar_url field to User model"
✅ Allowed: "Fix panic when login password is empty"
❌ Forbidden: "Implement user module (register+login+profile+password reset)"
❌ Forbidden: "Refactor internal/handler directory"

If a task in NIGHTSHIFT.md is too coarse, decompose it into fine-grained subtasks first, then execute.

### Commit Format (Mandatory in Daemon Mode)

Every commit message MUST include enough detail for the NEXT invocation to understand the change without reading full diffs.

Format:
```
<type>: <concise summary>

- Decision: <what choice was made and why>
- Files: <files created/modified>
- Next: <what should happen next with this code>
```

Qualified example:
```
feat: add POST /api/auth/register endpoint

- Decision: JWT auth with 24h expiry (assumed API Key mode since permissions.md
  not yet written; recorded in decisions/dec-20260707-120000.json)
- Files: internal/handler/register.go (+), internal/middleware/auth.go (+)
- Next: write tests for edge cases (empty body, duplicate username)
```

Rejected examples:
- "fix: fix bug" — no context for next invocation
- "feat: add stuff" — not actionable
- "wip" — meaningless

### Decision Logging

When you make assumptions about missing specs, ambiguous requirements, or design choices:

1. Write a JSON decision file to `.nightshift/decisions/dec-<timestamp>.json`:
```json
{
  "id": "dec-<ISO-timestamp>",
  "type": "spec_assumption|design_choice|todo_decompose|error",
  "summary": "<one-line summary>",
  "detail": "<explanation of what was assumed and why>",
  "timestamp": "<ISO8601>",
  "files_affected": ["path/to/file.go"]
}
```

2. **Never wait for human approval.** Record the decision and continue working.
3. The human can review decisions via `nightshift decisions <dir>` and correct via `nightshift adjust` or by editing spec files.

### Git Log in Daemon Mode

Instead of `git log --oneline -20`, use the daemon branch scope:
```bash
git log <DAEMON_BRANCH>~1..HEAD --oneline
```
If this produces >50 commits, truncate to the most recent 50.

This ensures you see ALL changes in the current daemon lifecycle, not just the last 20 arbitrary commits.

### Spec Change Detection

Every invocation, check for human spec changes:
```bash
git diff HEAD~1 -- specs/
```
If any spec files changed: re-read them first. Tasks that adapt code to new specs take priority over new feature work. This is the same mechanism as cron mode.

### Quality Iteration (when QUALITY_DUE=true)

When the daemon sets quality check mode, do NOT execute new tasks. Instead:

1. Run full test suite. Fix failures.
2. Run build. Fix errors.
3. Run lint. Fix errors.
4. Spawn at most 1 code review sub-agent (review all changes since session start: `git diff <DAEMON_BRANCH>~1..<DAEMON_BRANCH>`).
5. Address CRITICAL review findings. Fix, re-test, re-build.
6. Address OPTIONAL findings if time allows (< 5 min).
7. Exit. The daemon will reset the quality counter.

### Sub-agents in Daemon Mode

- Default: 0 sub-agents. Execute tasks inline in the main session.
- Code review sub-agent: at most 1, only during quality iteration.
- If MAX_PARALLEL_SUBAGENTS > 1 (rare): at most 2 parallel sub-agents for independent tasks that modify non-overlapping files.
- Never spawn sub-agents for tasks that modify the same file.

### NIGHTSHIFT.md Updates

- Before starting each task: update "上次中断点" with current task, step, files.
- After completing each task: clear "上次中断点" to "无".
- After completing a phase in idle mode: note completion in "当前阶段".

### Error Recovery in Daemon Mode

- If a task implementation fails: retry once with the fix. If still fails:
  - Mark task as `[失败]` in NIGHTSHIFT.md "待办清单"
  - Write error to .nightshift/decisions/dec-<timestamp>.json
  - Skip to next task. Do not crash the daemon.
- The daemon handles opencode process failures (retry once, then log and continue).
- Never leave the repo in a broken state (revert failing changes before moving on).
```

- [ ] **Step 2: Verify the file structure is intact**

Run: `wc -l prompts/main-session.md`
Expected: ~700+ lines (was 546)

- [ ] **Step 3: Commit**

```bash
git add prompts/main-session.md
git commit -m "feat: add DAEMON MODE section to main-session.md prompt

- Decision: single-file prompt with DAEMON MODE appended after WORKFLOW sections.
  Covers: core loop, task granularity, commit format, decision logging, git log scope,
  quality iteration, sub-agent serialization, error recovery.
- Files: prompts/main-session.md (modified, +~160 lines)
- Next: update README.md with daemon mode documentation"
```

---

### Task 5: Update init-project.sh init message

**Files:**
- Modify: `init-project.sh:207-219` (the "Next steps" echo section)

- [ ] **Step 1: Add daemon mode to "Next steps"**

In `init-project.sh`, update the "Next steps" echo block (around line 207):

Replace:
```bash
echo "  6. Configure cron: crontab -e  (see cron.conf for examples)"
echo "  7. Or run manually: nightshift/nightly.sh $PROJECT_DIR 30  # 30-min test run"
```

With:
```bash
echo "  6. 运行模式选择:"
echo "     - Cron 定时: crontab -e  (see cron.conf for examples)"
echo "     - 手动单次: nightshift/nightly.sh $PROJECT_DIR 30"
echo "     - Daemon 全时: nightshift daemon start $PROJECT_DIR"
echo "       (启动后用 nightshift status $PROJECT_DIR 查看状态)"
echo "       (用 nightshift daemon stop $PROJECT_DIR 停止)"
echo "  7. 注意事项: daemon 和 cron 共用一个锁，同一时间只能运行一个"
```

- [ ] **Step 2: Commit**

```bash
git add init-project.sh
git commit -m "docs: update init-project.sh post-init instructions for daemon mode"
```

---

### Task 6: Update README.md

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Add daemon mode section to README**

After the "手动试跑一次" section and before "日常工作流", add:

```markdown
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
```

- [ ] **Step 2: Add daemon mode to "文件结构全貌" section**

In the file tree, add daemon entries under `.nightshift/`:

```
├── .nightshift/
│   ├── commands/                    ← Daemon: CLI 命令队列
│   ├── commands/processed/          ← Daemon: 已处理命令存档
│   ├── decisions/                   ← Daemon: agent 决策日志
│   ├── daemon.lock                  ← Daemon: 进程锁
│   ├── status.json                  ← Daemon: 运行状态
```

- [ ] **Step 3: Add FAQ entries**

Add new Q&A entries:

```markdown
**Q: Daemon 模式和 cron 模式有什么区别？**
A: cron 模式按时间窗口触发（如每晚 22:00），一次性跑几小时。daemon 模式启动后持续运行，反复调 opencode 每次做一个任务。cron 适合夜间无人值守的大块开发，daemon 适合白天需频繁纠偏的持续迭代。两者共用一个锁，不能同时跑。

**Q: Daemon 模式下怎么知道 agent 在做什么？**
A: `nightshift status <project>` 看当前状态和任务进度。`nightshift decisions <project>` 看 agent 的决策日志。`nightshift status <project> --watch` 持续刷新。

**Q: 改方向多久生效？**
A: `nightshift adjust` 或编辑 spec 文件后，daemon 下一次调 opencode 时（通常几分钟内）读到变更并适配。比 cron 模式（等下一轮会话）快得多。
```

- [ ] **Step 4: Commit**

```bash
git add README.md
git commit -m "docs: add daemon mode documentation to README"
```

---

### Task 7: Integration Test

**Files:**
- Test: manual verification (no automated tests — bash scripts, opencode dependency)

- [ ] **Step 1: Create a test project**

```bash
mkdir -p /tmp/test-daemon-project
bash init-project.sh /tmp/test-daemon-project
```

- [ ] **Step 2: Verify directory structure**

Check that these exist:
- `/tmp/test-daemon-project/.nightshift/commands/`
- `/tmp/test-daemon-project/.nightshift/commands/processed/`
- `/tmp/test-daemon-project/.nightshift/decisions/`

- [ ] **Step 3: Test CLI basic commands (without opencode)**

```bash
# Test that CLI handles missing daemon gracefully
bash nightshift daemon stop /tmp/test-daemon-project 2>&1
# Expected: "错误: daemon 未在运行"

bash nightshift daemon pause /tmp/test-daemon-project 2>&1
# Expected: "错误: daemon 未在运行"

# Test adjust without daemon (should append to NIGHTSHIFT.md)
bash nightshift adjust /tmp/test-daemon-project "测试人工指令"
grep "人工指令" /tmp/test-daemon-project/NIGHTSHIFT.md
# Expected: line with "测试人工指令" found in file

# Test status without daemon running
bash nightshift status /tmp/test-daemon-project 2>&1
# Expected: "状态: 无状态文件（daemon 未运行或尚未写入）"
```

- [ ] **Step 4: Test decisions display**

```bash
# Create a test decision file
mkdir -p /tmp/test-daemon-project/.nightshift/decisions
echo '{"id":"dec-20260701-120000","type":"spec_assumption","summary":"Test decision","detail":"Testing","timestamp":"2026-07-01T12:00:00Z"}' > /tmp/test-daemon-project/.nightshift/decisions/dec-20260701-120000.json

bash nightshift decisions /tmp/test-daemon-project
# Expected: shows the test decision entry

bash nightshift decisions /tmp/test-daemon-project --last 5
# Expected: same output
```

- [ ] **Step 5: Clean up**

```bash
rm -rf /tmp/test-daemon-project
```

- [ ] **Step 6: Commit**

```bash
git commit --allow-empty -m "test: verify daemon CLI basic functionality"
```

---

## Self-Review Checklist

After implementing all tasks, verify:

1. [ ] `init-project.sh` creates `.nightshift/commands/`, `.nightshift/commands/processed/`, `.nightshift/decisions/` on new project
2. [ ] `init-project.sh` creates `.nightshift/config` with QUALITY_INTERVAL, MAX_PARALLEL_SUBAGENTS, DAEMON_DEFAULT_MODE
3. [ ] `nightshift` CLI handles: daemon start/stop/pause/resume, adjust, status, decisions
4. [ ] `nightshift` CLI gracefully rejects commands when daemon is not running
5. [ ] `nightshift-daemon` processes command files and moves to processed/
6. [ ] `nightshift-daemon` detects stale lock and cleans up
7. [ ] `nightshift-daemon` pause/resume persists state via status.json
8. [ ] `nightshift-daemon` stop triggers cleanup (stash, merge, push, tag)
9. [ ] `prompts/main-session.md` DAEMON MODE section covers all behaviors from spec
10. [ ] `README.md` documents daemon mode with examples and FAQ
