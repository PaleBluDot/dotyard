# The list to pick from for dotyard unlink without a tool name.

# Shows the tools in dotyard.conf and removes the ones that are picked, after asking
# once. Required tools aren't in the list.
# Exit code: 1 when a tool failed.
unlink_picked_tools() {
  local tool number required_tools=""
  local -a removable_tools=() picked_tools=()
  require_manifest
  while IFS= read -r tool; do
    if tool_is_required "$tool"; then
      required_tools="${required_tools:+$required_tools, }$tool"
    else
      removable_tools+=("$tool")
    fi
  done < <(list_config_tools)
  require_terminal "the list of tools" unlink
  # Only one line per tool. The details go to the log.
  QUIET=true

  if [[ ${#removable_tools[@]} -eq 0 ]]; then
    print_always "No tools in dotyard.conf to unlink${required_tools:+ (required: $required_tools)}."
    return 0
  fi
  print_on_terminal ""
  if ! show_list pick_tools_to_unlink_with_gum pick_tools_to_unlink_by_number "$required_tools" "${removable_tools[@]}"; then
    print_always "Cancelled; nothing changed."
    return 0
  fi
  for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
    picked_tools+=("${removable_tools[number - 1]}")
  done
  if [[ ${#picked_tools[@]} -eq 0 ]]; then
    print_always "Nothing picked; nothing changed."
    return 0
  fi
  if ! confirm_unlinking "${picked_tools[@]}"; then
    print_always "Nothing changed."
    return 0
  fi
  ask_sudo_password unlink "${picked_tools[@]}"
  take_down_picked_tools "${picked_tools[@]}"
}

# Says whether unlinking a tool leaves its package, because dotyard didn't install it.
#   $1: the tool
tool_keeps_its_package() {
  [[ -z $(list_remembered_packages "$1") ]] && tool_is_installed "$1"
}

# Asks once whether to unlink the picked tools. Not in a dry run, which changes
# nothing, and not with --force, which means no questions.
#   $@: the picked tools
# Exit code: 1 when the answer is no.
confirm_unlinking() {
  local tool tools_to_remove="" tools_to_unlink="" question
  if [[ $DRY_RUN == true || $FORCE == true ]]; then
    return 0
  fi
  for tool in "$@"; do
    if tool_keeps_its_package "$tool"; then
      tools_to_unlink+="${tools_to_unlink:+, }$tool"
    else
      tools_to_remove+="${tools_to_remove:+, }$tool"
    fi
  done
  if [[ -z $tools_to_unlink ]]; then
    question="Unlink and remove $tools_to_remove"
  else
    question="${tools_to_remove:+Unlink and remove $tools_to_remove. }Unlink $tools_to_unlink (the package stays: dotyard didn't install it)"
  fi
  ask_yes_or_no "$question?"
}

# Lets the user pick with gum. Puts the numbers of the picked tools in
# PICKED_NUMBERS.
#   $1: the required tools, with commas between
#   $2 and on: the tools to pick from
# Exit code: gum's.
pick_tools_to_unlink_with_gum() {
  local required_tools="$1" tool picked_rows number=0
  shift
  PICKED_NUMBERS=()
  local -a rows=()
  set_gum_name_width "$@"
  for tool in "$@"; do
    rows+=("$(print_gum_row "$tool" "$(describe_tool_state "$tool")")")
  done
  if [[ -n $required_tools ]]; then
    print_on_terminal "Required, not listed (unlink --force <tool>): $required_tools"
  fi
  picked_rows="$(pick_many_with_gum "Tools to unlink and remove" "" "${rows[@]}")" || return $?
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
  print_on_terminal "Tools in dotyard.conf:"
  for tool in "$@"; do
    number=$((number + 1))
    print_on_terminal "$(printf '  %2d) %-16s %s' "$number" "$tool" "$(describe_tool_state "$tool")")"
  done
  if [[ -n $required_tools ]]; then
    print_on_terminal "  Required (not listed; unlink --force <tool>): $required_tools"
  fi
  while true; do
    ask_for_answer "Unlink and remove: numbers (a = all), Enter = nothing: "
    if [[ -z $TYPED_ANSWER ]] || read_picked_numbers "$TYPED_ANSWER" "$#"; then
      return 0
    fi
  done
}

# Removes the picked tools, with one line for each.
#   $@: the picked tools
# Exit code: 1 when a tool failed.
take_down_picked_tools() {
  local tool any_failed=false what_was_done
  for tool in "$@"; do
    SOMETHING_CHANGED=false
    # take_down_tool doesn't set it for every tool.
    PACKAGES_KEPT_FOR_OTHERS=""
    what_was_done="unlinked and removed"
    if tool_keeps_its_package "$tool"; then
      what_was_done="unlinked (the package stays: dotyard didn't install it)"
    fi
    if ! take_down_tool "$tool"; then
      print_always "  $tool: failed (see the messages above)"
      any_failed=true
      continue
    fi
    if [[ -n $PACKAGES_KEPT_FOR_OTHERS ]]; then
      what_was_done="unlinked (kept $PACKAGES_KEPT_FOR_OTHERS: other packages need it)"
    fi
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: unlink $tool"
    else
      print_always "  $tool: $what_was_done"
    fi
  done
  if [[ $any_failed == true ]]; then
    exit 1
  fi
}
