#!/bin/bash
# smoke.sh — lightweight regression tests for the Nightshift CLI.
# Targets Linux/bash (the framework's runtime environment).
# Run: bash tests/smoke.sh

set -u  # deliberate: tests assert explicitly, do not use -e

NS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NS="$NS_DIR/nightshift"
FAKE_DIR="/tmp/nightshift-smoke-nonexistent-$$"

PASS=0
FAIL=0

ok()   { PASS=$((PASS+1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL+1)); printf 'FAIL - %s\n' "$1"; }

assert_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if printf '%s' "$haystack" | grep -q -e "$needle"; then
        ok "$desc"
    else
        fail "$desc"
        printf '      expected to contain: %s\n      got: %s\n' "$needle" "$haystack"
    fi
}

# 1. usage on no args / --help
out=$(bash "$NS" 2>&1);        assert_contains "no args prints usage" "$out" 'Usage:'
out=$(bash "$NS" --help 2>&1); assert_contains "--help prints usage" "$out" 'Usage:'

# 2. compound command parsing (regression: <cmd> <sub> <dir> off-by-one)
out=$(bash "$NS" daemon stop "$FAKE_DIR" 2>&1)
assert_contains "daemon stop reaches stop branch" "$out" 'daemon 未在运行'

out=$(bash "$NS" daemon pause "$FAKE_DIR" 2>&1)
assert_contains "daemon pause reaches pause branch" "$out" 'daemon 未在运行'

out=$(bash "$NS" daemon resume "$FAKE_DIR" 2>&1)
assert_contains "daemon resume reaches resume branch" "$out" 'daemon 未在运行'

out=$(bash "$NS" project derive "$FAKE_DIR" --app foo 2>&1)
assert_contains "project derive reaches derive branch" "$out" '缺少 NIGHTSHIFT.md'

# 3. single commands
out=$(bash "$NS" status "$FAKE_DIR" 2>&1)
assert_contains "status reaches status branch" "$out" '无状态文件'

out=$(bash "$NS" decisions "$FAKE_DIR" 2>&1)
assert_contains "decisions reaches decisions branch" "$out" '无决策日志'

out=$(bash "$NS" rollback "$FAKE_DIR" --tag not-a-tag 2>&1)
assert_contains "rollback reaches rollback branch" "$out" "tag 'not-a-tag' 不存在"

# 4. agent adapters (opencode / claude): interface + command assembly
FAKE_BIN=$(mktemp -d)
printf '#!/bin/bash\necho "ARGS: $*"\n' > "$FAKE_BIN/opencode"
printf '#!/bin/bash\necho "ARGS: $*"\n' > "$FAKE_BIN/claude"
chmod +x "$FAKE_BIN/opencode" "$FAKE_BIN/claude"
export PATH="$FAKE_BIN:$PATH"

# shellcheck disable=SC1091
source "$NS_DIR/agents/opencode.sh"
[ "$(agent_name)" = "opencode" ] && ok "opencode agent_name" || fail "opencode agent_name"
[ "$(agent_subagent_tool)" = "task" ]     && ok "opencode sub-agent tool" || fail "opencode sub-agent tool"
out=$(agent_run "hello" "$FAKE_BIN" "my-model" "" 2>&1)
assert_contains "opencode agent_run assembles command" "$out" 'run hello --dir'

# shellcheck disable=SC1091
source "$NS_DIR/agents/claude.sh"
[ "$(agent_name)" = "claude" ] && ok "claude agent_name" || fail "claude agent_name"
[ "$(agent_subagent_tool)" = "Task" ]  && ok "claude sub-agent tool" || fail "claude sub-agent tool"
out=$(agent_run "hello" "$FAKE_BIN" "my-model" "" 2>&1)
assert_contains "claude agent_run assembles command" "$out" '-p hello --dangerously-skip-permissions --model my-model'

rm -rf "$FAKE_BIN"

# 5. evolve.sh + import-skill.sh usage dispatch
EV="$NS_DIR/evolve.sh"
out=$(bash "$EV" 2>&1);       assert_contains "evolve.sh no args prints usage" "$out" 'Usage:'
out=$(bash "$EV" --help 2>&1); assert_contains "evolve.sh --help prints usage" "$out" 'Usage:'

IMPORT="$NS_DIR/tools/import-skill.sh"
out=$(bash "$IMPORT" 2>&1); assert_contains "import-skill.sh no args prints usage" "$out" '用法:'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
