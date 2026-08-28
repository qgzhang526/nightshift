#!/bin/bash
# trial.sh — controlled-trial gate: run nightly.sh end-to-end against a seed
# project using a mock agent (no real model / no network). Verifies the shell
# pipeline (config → adapter → preflight → lock → launch → post-session) holds.
#
# Run: bash tests/trial.sh   (targets Linux/bash; requires git + flock + timeout)

set -u  # deliberate: tests assert explicitly

NS_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# trial.sh exercises nightly.sh, which relies on Linux util-linux tools.
for tool in git flock timeout; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "ERROR: required tool '$tool' not found — trial.sh targets Linux (e.g. CI ubuntu-latest)" >&2
        exit 1
    }
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. Copy the seed project and make it a git repo (needed for tag/branch ops)
cp -r "$NS_DIR/tests/fixtures/seed-project" "$TMP/seed"
(
  cd "$TMP/seed" || exit 1
  git init -q
  git config user.email "trial@example.com"
  git config user.name "nightshift-trial"
  git add -A
  git commit -qm "seed"
)

# 2. Mock agent binary (opencode) that proves it was invoked through the adapter
mkdir -p "$TMP/bin"
cat > "$TMP/bin/opencode" <<'EOF'
#!/bin/bash
echo "MOCK_AGENT_RAN"
exit 0
EOF
chmod +x "$TMP/bin/opencode"
export PATH="$TMP/bin:$PATH"

# 3. Run nightly.sh for a 1-minute window, logs into the temp dir (no /var/log needed)
LOG="$TMP/nightly.log"
NIGHTSHIFT_LOG_DIR="$TMP" "$NS_DIR/nightly.sh" "$TMP/seed" 1 > "$LOG" 2>&1
status=$?

# 4. Assertions
PASS=0
FAIL=0
check() {
  local desc="$1" cond="$2"
  if [ "$cond" -eq 0 ]; then
    PASS=$((PASS+1)); printf 'ok   - %s\n' "$desc"
  else
    FAIL=$((FAIL+1)); printf 'FAIL - %s\n' "$desc"
  fi
}

[ "$status" -eq 0 ];                          check "nightly.sh exits 0" $?
grep -q "MOCK_AGENT_RAN" "$LOG";              check "agent invoked via adapter" $?
grep -q "Agent adapter loaded" "$LOG";        check "agent adapter loaded" $?
grep -q "Pre-flight checks passed" "$LOG";    check "pre-flight passed" $?
grep -q "Session branch" "$LOG";              check "session branch step reached" $?

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
