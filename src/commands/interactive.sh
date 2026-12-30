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
  require_manifest
  local tool
  local -a here=()
  while IFS= read -r tool; do
    if tool_is_used_here "$tool"; then
      here+=("$tool")
    fi
  done < <(list_manifest_tools)
  ask_sudo_password link ${here[@]+"${here[@]}"}
  require_terminal
  QUIET=true
  INTERACTIVE_FAILED=false
  show_setup_screen
  print_next_steps
  if [[ $INTERACTIVE_FAILED == true ]]; then
    exit 1
  fi
}

# dotyard unlink with no tool: pick from the tools in config.yml (not the
# required ones).
unlink_picked_tools() {
  require_manifest
  local -a names=()
  local name n failed=false kept=""
  while IFS= read -r name; do
    if tool_is_required "$name"; then
      kept="${kept:+$kept, }$name"
    else
      names+=("$name")
    fi
  done < <(list_config_tools)
  ask_sudo_password unlink ${names[@]+"${names[@]}"}
  require_terminal
  QUIET=true

  print_always ""
  if [[ ${#names[@]} -eq 0 ]]; then
    print_always "No tools in config.yml to unlink${kept:+ (required: $kept)}."
    return 0
  fi
  if can_use_gum; then
    local -a rows=()
    local chosen
    GUM_NAME_WIDTH=4
    for name in "${names[@]}"; do
      if [[ ${#name} -gt $GUM_NAME_WIDTH ]]; then
        GUM_NAME_WIDTH=${#name}
      fi
    done
    for name in "${names[@]}"; do
      rows+=("$(print_gum_row "$name")")
    done
    if [[ -n $kept ]]; then
      print_always "Required, not listed (unlink --force <tool>): $kept"
    fi
    if ! chosen="$(pick_many_with_gum "Unlink and remove (keys below)" "" "${rows[@]}")"; then
      print_always "Cancelled; nothing changed."
      return 0
    fi
    PICKED_NUMBERS=()
    for ((n = 0; n < ${#names[@]}; n++)); do
      if [[ $'\n'$chosen$'\n' == *$'\n'"${rows[n]}"$'\n'* ]]; then
        PICKED_NUMBERS+=("$((n + 1))")
      fi
    done
    if [[ ${#PICKED_NUMBERS[@]} -eq 0 ]]; then
      return 0
    fi
  else
    print_always "Tools in config.yml:"
    for ((n = 0; n < ${#names[@]}; n++)); do
      print_always "$(printf '  %2d) %-16s %s' "$((n + 1))" "${names[n]}" "$(describe_tool_state "${names[n]}")")"
    done
    if [[ -n $kept ]]; then
      print_always "  Required (not listed; unlink --force <tool>): $kept"
    fi
    while true; do
      ask_for_answer "Unlink and remove: numbers (a = all), Enter = nothing: "
      if [[ -z $TYPED_ANSWER ]]; then
        return 0
      fi
      if read_picked_numbers "$TYPED_ANSWER" "${#names[@]}"; then
        break
      fi
    done
  fi

  for n in "${PICKED_NUMBERS[@]}"; do
    name="${names[n - 1]}"
    SOMETHING_CHANGED=false
    if ! take_down_tool "$name"; then
      print_always "  $name: failed (see the messages above)"
      failed=true
    elif [[ $DRY_RUN == true ]]; then
      print_always "  Test: unlink $name"
    else
      print_always "  $name: unlinked and removed"
    fi
  done
  if [[ $failed == true ]]; then
    exit 1
  fi
}
