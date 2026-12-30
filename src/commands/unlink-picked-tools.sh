# The list to pick from for dotyard unlink without a tool name.

# Shows the tools in dotyard.conf and removes the ones that are picked. Required
# tools aren't in the list.
# Exit code: 1 when a tool failed.
unlink_picked_tools() {
  local tool required_tools=""
  local -a removable_tools=()
  require_manifest
  while IFS= read -r tool; do
    if tool_is_required "$tool"; then
      required_tools="${required_tools:+$required_tools, }$tool"
    else
      removable_tools+=("$tool")
    fi
  done < <(list_config_tools)
  ask_sudo_password unlink ${removable_tools[@]+"${removable_tools[@]}"}
  require_terminal
  # Only one line per tool. The details go to the log.
  QUIET=true

  print_always ""
  if [[ ${#removable_tools[@]} -eq 0 ]]; then
    print_always "No tools in dotyard.conf to unlink${required_tools:+ (required: $required_tools)}."
    return 0
  fi
  if can_use_gum; then
    pick_tools_to_unlink_with_gum "$required_tools" "${removable_tools[@]}"
  else
    pick_tools_to_unlink_by_number "$required_tools" "${removable_tools[@]}"
  fi
  take_down_picked_tools "${removable_tools[@]}"
}

# Lets the user pick with gum. Puts the numbers of the picked tools in
# PICKED_NUMBERS, and none when the user cancelled.
#   $1: the required tools, with commas between
#   $2 and on: the tools to pick from
pick_tools_to_unlink_with_gum() {
  local required_tools="$1" tool picked_rows number=0
  shift
  PICKED_NUMBERS=()
  local -a rows=()
  set_gum_name_width "$@"
  for tool in "$@"; do
    rows+=("$(print_gum_row "$tool")")
  done
  if [[ -n $required_tools ]]; then
    print_always "Required, not listed (unlink --force <tool>): $required_tools"
  fi
  if ! picked_rows="$(pick_many_with_gum "Unlink and remove (keys below)" "" "${rows[@]}")"; then
    print_always "Cancelled; nothing changed."
    return 0
  fi
  for ((number = 1; number <= ${#rows[@]}; number++)); do
    if is_line_in_list "${rows[number - 1]}" "$picked_rows"; then
      PICKED_NUMBERS+=("$number")
    fi
  done
}

# Lets the user pick from a numbered list. Puts the numbers of the picked tools
# in PICKED_NUMBERS.
#   $1: the required tools, with commas between
#   $2 and on: the tools to pick from
pick_tools_to_unlink_by_number() {
  local required_tools="$1" tool number=0
  shift
  PICKED_NUMBERS=()
  print_always "Tools in dotyard.conf:"
  for tool in "$@"; do
    number=$((number + 1))
    print_always "$(printf '  %2d) %-16s %s' "$number" "$tool" "$(describe_tool_state "$tool")")"
  done
  if [[ -n $required_tools ]]; then
    print_always "  Required (not listed; unlink --force <tool>): $required_tools"
  fi
  while true; do
    ask_for_answer "Unlink and remove: numbers (a = all), Enter = nothing: "
    if [[ -z $TYPED_ANSWER ]] || read_picked_numbers "$TYPED_ANSWER" "$#"; then
      return 0
    fi
  done
}

# Removes the tools in PICKED_NUMBERS, with one line for each.
#   $@: the tools that were in the list
# Exit code: 1 when a tool failed.
take_down_picked_tools() {
  local number tool any_failed=false
  for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
    # ${!number} is the argument with that number: $1, $2, ...
    tool="${!number}"
    SOMETHING_CHANGED=false
    if ! take_down_tool "$tool"; then
      print_always "  $tool: failed (see the messages above)"
      any_failed=true
    elif [[ $DRY_RUN == true ]]; then
      print_always "  Test: unlink $tool"
    else
      print_always "  $tool: unlinked and removed"
    fi
  done
  if [[ $any_failed == true ]]; then
    exit 1
  fi
}
