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
    if printf '%s' "$haystack" | grep -q "$needle"; then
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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
