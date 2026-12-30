# Chooses which tools a command works on.
#
# _pick_tools fills TOOLS with the tools named on the command line, or with
# every tool in config.yml when none are named.

# Tools to act on, into TOOLS (in run order): the ones named, or every tool
# in config.yml. Unknown names stop the run before anything changes.
TOOLS=()
_pick_tools() {
  local cmd="$1" tool
  shift
  TOOLS=()
  if [[ $# -gt 0 ]]; then
    for tool in "$@"; do
      if ! _tool_exists "$tool"; then
        log error "unknown tool: $tool (tools: $(_tool_names))"
        exit 2
      fi
    done
    while IFS= read -r tool; do
      TOOLS+=("$tool")
    done < <(_order_tools "$@")
  else
    # shellcheck disable=SC2046
    while IFS= read -r tool; do
      TOOLS+=("$tool")
    done < <(_order_tools $(_listed_tools))
    if [[ ${#TOOLS[@]} -eq 0 && $cmd == update ]]; then
      log info "update: no tools in config.yml yet; no hooks to run"
    elif [[ ${#TOOLS[@]} -eq 0 ]]; then
      log info "$cmd: no tools in config.yml yet; name one: dotyard $cmd <tool> (or run dotyard to pick)"
    fi
  fi
  log debug "$cmd: tools: ${TOOLS[*]:-<none>}"
}
