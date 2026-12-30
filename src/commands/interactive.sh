# The interactive setup: dotyard with no command.
#
# Also the list to pick from when unlink is run without naming a tool.

# Stubs: each one is replaced in its build step (plan Section 16).
# Expected failures log a message and exit with a code; the ERR trap is
# only for failures nobody planned for.
_not_built() {
  log error "$1: not built yet (Step $2)"
  exit 1
}
cmd_interactive() { _interactive_link; }

# dotyard with no command.
_interactive_link() {
  _require_config
  local tool
  local -a here=()
  while IFS= read -r tool; do
    if _tool_is_used_here "$tool"; then
      here+=("$tool")
    fi
  done < <(manifest_tools)
  _require_sudo link ${here[@]+"${here[@]}"}
  _require_tty
  QUIET=true
  INTERACTIVE_FAILED=false
  _screen_tools
  _next_steps
  if [[ $INTERACTIVE_FAILED == true ]]; then
    exit 1
  fi
}

# dotyard unlink with no tool: pick from the tools in config.yml (not the
# required ones).
_interactive_unlink() {
  _require_config
  local -a names=()
  local name n failed=false kept=""
  while IFS= read -r name; do
    if _tool_is_required "$name"; then
      kept="${kept:+$kept, }$name"
    else
      names+=("$name")
    fi
  done < <(_listed_tools)
  _require_sudo unlink ${names[@]+"${names[@]}"}
  _require_tty
  QUIET=true

  ui ""
  if [[ ${#names[@]} -eq 0 ]]; then
    ui "No tools in config.yml to unlink${kept:+ (required: $kept)}."
    return 0
  fi
  if _use_gum; then
    local -a rows=()
    local chosen
    GUM_WIDTH=4
    for name in "${names[@]}"; do
      if [[ ${#name} -gt $GUM_WIDTH ]]; then
        GUM_WIDTH=${#name}
      fi
    done
    for name in "${names[@]}"; do
      rows+=("$(_gum_row "$name")")
    done
    if [[ -n $kept ]]; then
      ui "Required, not listed (unlink --force <tool>): $kept"
    fi
    if ! chosen="$(_gum_pick "Unlink and remove (keys below)" "" "${rows[@]}")"; then
      ui "Cancelled; nothing changed."
      return 0
    fi
    PICKS=()
    for ((n = 0; n < ${#names[@]}; n++)); do
      if [[ $'\n'$chosen$'\n' == *$'\n'"${rows[n]}"$'\n'* ]]; then
        PICKS+=("$((n + 1))")
      fi
    done
    if [[ ${#PICKS[@]} -eq 0 ]]; then
      return 0
    fi
  else
    ui "Tools in config.yml:"
    for ((n = 0; n < ${#names[@]}; n++)); do
      ui "$(printf '  %2d) %-16s %s' "$((n + 1))" "${names[n]}" "$(_state_text "${names[n]}")")"
    done
    if [[ -n $kept ]]; then
      ui "  Required (not listed; unlink --force <tool>): $kept"
    fi
    while true; do
      _ask "Unlink and remove: numbers (a = all), Enter = nothing: "
      if [[ -z $ANSWER ]]; then
        return 0
      fi
      if _parse_picks "$ANSWER" "${#names[@]}"; then
        break
      fi
    done
  fi

  for n in "${PICKS[@]}"; do
    name="${names[n - 1]}"
    CHANGED=false
    if ! _unlink_tool "$name"; then
      ui "  $name: failed (see the messages above)"
      failed=true
    elif [[ $DRY_RUN == true ]]; then
      ui "  Test: unlink $name"
    else
      ui "  $name: unlinked and removed"
    fi
  done
  if [[ $failed == true ]]; then
    exit 1
  fi
}
