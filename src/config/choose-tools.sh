# Chooses which tools a command works on.

# The tools of this run, in the order they are handled. Set by choose_tools.
SELECTED_TOOLS=()

# Fills SELECTED_TOOLS with the tools named on the command line, or with every
# tool in dotyard.conf when none are named. An unknown name stops the run with
# exit code 2, before anything has changed.
#   $1: the command, for messages
#   $2 and on: the tools
choose_tools() {
  local command_name="$1" tool
  shift
  for tool in "$@"; do
    if ! tool_exists "$tool"; then
      log error "unknown tool: $tool (tools: $(join_manifest_tool_names)). When dotyard doesn't support a tool, $HOOK_HINT"
      exit 2
    fi
  done
  if [[ $# -eq 0 ]]; then
    # Not quoted on purpose: every line has to become an argument of its own.
    # shellcheck disable=SC2046
    set -- $(list_config_tools)
  fi

  SELECTED_TOOLS=()
  while IFS= read -r tool; do
    SELECTED_TOOLS+=("$tool")
  done < <(sort_tools_in_run_order "$@")

  if [[ ${#SELECTED_TOOLS[@]} -eq 0 && $command_name == update ]]; then
    log info "update: no tools in dotyard.conf yet; no hooks to run"
  elif [[ ${#SELECTED_TOOLS[@]} -eq 0 ]]; then
    log info "$command_name: no tools in dotyard.conf yet; name one: dotyard $command_name <tool> (or run dotyard to pick)"
  fi
  log debug "$command_name: tools: ${SELECTED_TOOLS[*]:-<none>}"
}
