# Chooses which tools a command works on.
#
# choose_tools fills SELECTED_TOOLS with the tools named on the command line, or with
# every tool in config.yml when none are named.

# Tools to act on, into SELECTED_TOOLS (in run order): the ones named, or every tool
# in config.yml. Unknown names stop the run before anything changes.
SELECTED_TOOLS=()
choose_tools() {
  local cmd="$1" tool
  shift
  SELECTED_TOOLS=()
  if [[ $# -gt 0 ]]; then
    for tool in "$@"; do
      if ! tool_exists "$tool"; then
        log error "unknown tool: $tool (tools: $(join_manifest_tool_names))"
        exit 2
      fi
    done
    while IFS= read -r tool; do
      SELECTED_TOOLS+=("$tool")
    done < <(sort_tools_in_run_order "$@")
  else
    # shellcheck disable=SC2046
    while IFS= read -r tool; do
      SELECTED_TOOLS+=("$tool")
    done < <(sort_tools_in_run_order $(list_config_tools))
    if [[ ${#SELECTED_TOOLS[@]} -eq 0 && $cmd == update ]]; then
      log info "update: no tools in config.yml yet; no hooks to run"
    elif [[ ${#SELECTED_TOOLS[@]} -eq 0 ]]; then
      log info "$cmd: no tools in config.yml yet; name one: dotyard $cmd <tool> (or run dotyard to pick)"
    fi
  fi
  log debug "$cmd: tools: ${SELECTED_TOOLS[*]:-<none>}"
}
