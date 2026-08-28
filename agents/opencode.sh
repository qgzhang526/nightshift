# opencode adapter for Nightshift.
# Implements the agent_* interface consumed by nightly.sh and nightshift-daemon.
# Sourced (never executed directly); see agents/README.md for the interface.

agent_name() { echo "opencode"; }

agent_check() {
    command -v opencode &>/dev/null
}

agent_run() {
    # $1=prompt  $2=project-dir  $3=model  $4=timeout-seconds(optional, empty = no timeout)
    local prompt="$1" dir="$2" model="$3" timeout_s="${4:-}"
    local cmd=(opencode run "$prompt" --dir "$dir")
    [ -n "$model" ] && cmd+=(--model "$model")
    if [ -n "$timeout_s" ]; then
        timeout "${timeout_s}s" "${cmd[@]}"
    else
        "${cmd[@]}"
    fi
}

agent_subagent_tool() { echo "task"; }

agent_config_template() { echo "opencode.jsonc"; }
