# Step 6 of the setup screen: does what was chosen.
#
# Every tool gets one line, such as "[3/12] nvim: unlinked and removed", and at the
# end there is a list of what worked and what failed. The details go to the log.

# How the tools went, for the end. The first three have commas between the names.
SET_UP_TOOLS=""
REMOVED_TOOLS=""
FAILED_TOOLS=""
UNCHANGED_TOOL_COUNT=0

# Says whether there is something to do for a tool: it was picked, or it was in
# dotyard.conf and isn't picked any more.
#   $1: its place in SETUP_TOOLS
setup_tool_needs_work() {
  [[ ${SETUP_IS_SELECTED[$1]} == true || ${SETUP_WAS_IN_CONFIG[$1]} == true ]]
}

# Says whether a tool is in one of the three groups that are handled in order.
#   $1: its place in SETUP_TOOLS
#   $2: the group: high, required or rest
setup_tool_is_in_group() {
  local index="$1" group="$2"
  if tool_has_high_priority "${SETUP_TOOLS[index]}"; then
    [[ $group == high ]]
  elif [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
    [[ $group == required ]]
  else
    [[ $group == rest ]]
  fi
}

# Installs and removes the tools as chosen in steps 1, 2 and 4.
apply_picked_tools() {
  local group index position=0
  # The places in SETUP_TOOLS, in the order to handle them.
  local -a run_order=()
  for group in high required rest; do
    for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
      if setup_tool_needs_work "$index" && setup_tool_is_in_group "$index" "$group"; then
        run_order+=("$index")
      fi
    done
  done

  for index in ${run_order[@]+"${run_order[@]}"}; do
    position=$((position + 1))
    SOMETHING_CHANGED=false
    show_progress "$position" "${#run_order[@]}" "${SETUP_TOOLS[index]}"
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      set_up_picked_tool "$index" "[$position/${#run_order[@]}]"
    else
      take_down_unpicked_tool "$index" "[$position/${#run_order[@]}]"
    fi
  done
}

# Prints the result of one tool, in the place of the line with the bar.
#   $1: the text in front of the line, such as [3/12]
#   $2: the tool and how it went
print_tool_result() {
  clear_progress_line
  print_always "  $1 $2"
}

# Sets up one tool and shows how it went.
#   $1: its place in SETUP_TOOLS
#   $2: the text in front of the line, such as [3/12]
set_up_picked_tool() {
  local tool="${SETUP_TOOLS[$1]}" progress="$2" config_list=tools
  if [[ ${SETUP_IS_REQUIRED[$1]} == true ]]; then
    config_list=required
  fi
  if ! set_up_tool "$tool" "$config_list"; then
    print_tool_result "$progress" "$tool: failed (see the messages above)"
    remember_failed_tool "$tool"
    return 0
  fi
  if [[ $SOMETHING_CHANGED != true ]]; then
    print_tool_result "$progress" "$tool: already installed and linked"
    UNCHANGED_TOOL_COUNT=$((UNCHANGED_TOOL_COUNT + 1))
    return 0
  fi
  SET_UP_TOOLS+="${SET_UP_TOOLS:+, }$tool"
  if [[ $DRY_RUN == true ]]; then
    print_tool_result "$progress" "Test: $(print_tool_with_version "$tool")"
  else
    print_tool_result "$progress" "$tool: installed and linked ($(print_installed_version "$tool"))"
  fi
}

# Removes one tool that was switched off, and shows how it went.
#   $1: its place in SETUP_TOOLS
#   $2: the text in front of the line, such as [3/12]
take_down_unpicked_tool() {
  local tool="${SETUP_TOOLS[$1]}" progress="$2" what_was_done="unlinked"
  # A package that dotyard didn't install stays. Look before it is gone.
  if [[ -n $(join_packages_to_remove "$tool") ]]; then
    what_was_done="unlinked and removed"
  fi
  if ! take_down_tool "$tool"; then
    print_tool_result "$progress" "$tool: unlinking failed (see the messages above)"
    remember_failed_tool "$tool"
    return 0
  fi
  REMOVED_TOOLS+="${REMOVED_TOOLS:+, }$tool"
  if [[ $DRY_RUN == true ]]; then
    print_tool_result "$progress" "Test: unlink $tool"
  else
    print_tool_result "$progress" "$tool: $what_was_done"
  fi
}

# Adds a tool to the ones that failed.
#   $1: the tool
remember_failed_tool() {
  FAILED_TOOLS+="${FAILED_TOOLS:+, }$1"
  SETUP_FAILED=true
}

# Shows what worked and what failed, at the end.
print_setup_result() {
  local result_title="Result:"
  if [[ $DRY_RUN == true ]]; then
    result_title="Test, nothing changed:"
  fi
  print_always ""
  print_always "$result_title"
  if [[ -n $SET_UP_TOOLS ]]; then
    print_always "  set up: $SET_UP_TOOLS"
  fi
  if [[ -n $REMOVED_TOOLS ]]; then
    print_always "  unlinked: $REMOVED_TOOLS"
  fi
  if [[ $UNCHANGED_TOOL_COUNT -gt 0 ]]; then
    print_always "  already right: $UNCHANGED_TOOL_COUNT"
  fi
  if [[ -n $FAILED_TOOLS ]]; then
    print_always "  failed: $FAILED_TOOLS"
  elif [[ $SETUP_FAILED == true ]]; then
    # The theme or the shell, which have their own line above.
    print_always "  not everything worked (see the messages above)"
  fi
}

# Switches to the theme from step 3. This comes after the tools, because a
# template is only used when its tool is installed.
apply_picked_theme() {
  if [[ -z $PICKED_THEME ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    print_always "  Test: theme $PICKED_THEME"
  elif apply_theme "$PICKED_THEME"; then
    print_always "  theme: $PICKED_THEME"
  else
    print_always "  theme: switching to $PICKED_THEME failed (see the messages above)"
    SETUP_FAILED=true
  fi
}

# Saves the login shell from step 4 in dotyard.conf, and changes it when needed.
# When changing fails, change_login_shell adds a next step for the user.
apply_picked_shell() {
  if [[ -z $PICKED_SHELL ]]; then
    return 0
  fi
  if ! save_setting shell "$PICKED_SHELL"; then
    SETUP_FAILED=true
  elif [[ $PICKED_SHELL == "$(print_login_shell)" ]]; then
    print_always "  shell: $PICKED_SHELL (already the login shell)"
  elif [[ $DRY_RUN == true ]]; then
    print_always "  Test: login shell $PICKED_SHELL (chsh)"
  elif change_login_shell; then
    print_always "  shell: $PICKED_SHELL is the login shell (log out and back in)"
  fi
}
