# Claude Code adapter for Nightshift.
# Implements the agent_* interface consumed by nightly.sh and nightshift-daemon.
# Sourced (never executed directly); see agents/README.md for the interface.
#
# Permission note: runs with --dangerously-skip-permissions to match Nightshift's
# unattended trust model (same as opencode's "*": "allow" + denylist). Safety is
# layered via the project-directory lock, prompt hard constraints, and the
# .nightshift/safety.bundle snapshot — not via Claude Code's permission prompts.

agent_name() { echo "claude"; }

agent_check() {
    command -v claude &>/dev/null
}

agent_run() {
    # $1=prompt  $2=project-dir  $3=model  $4=timeout-seconds(optional, empty = no timeout)
    local prompt="$1" dir="$2" model="$3" timeout_s="${4:-}"
    local cmd=(claude -p "$prompt" --dangerously-skip-permissions)
    [ -n "$model" ] && cmd+=(--model "$model")
    if [ -n "$timeout_s" ]; then
        ( cd "$dir" && timeout "${timeout_s}s" "${cmd[@]}" )
    else
        ( cd "$dir" && "${cmd[@]}" )
    fi
}

agent_subagent_tool() { echo "Task"; }

agent_config_template() { echo "CLAUDE.md"; }
