# The work of the setup screen: does what was chosen.
#
# Every tool gets one line, such as "[3/12] nvim: unlinked and removed", and at the
# end there is a list of what worked and what failed. The details go to the log.

# How the tools went, for the end. The first four have commas between the names.
SET_UP_TOOLS=""
REMOVED_TOOLS=""
FAILED_TOOLS=""
TOOLS_WAITING_FOR_SECRET="" # a file of theirs isn't filled in yet
UNCHANGED_TOOL_COUNT=0

# The tools where nothing had to be done yet, but that have a hook with "# run: last",
# with spaces between. How that hook goes decides where they are counted.
TOOLS_WAITING_FOR_HOOK=""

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

# Prints the choices that are forgotten when the work stops before these tools are
# done, with commas between. A tool that is in dotyard.conf already comes back by
# itself, unless something else about it was changed. The login shell comes last: it is
# changed and saved after all tools.
#   $@: the places in SETUP_TOOLS of the tools that aren't done
print_choices_to_pick_again() {
  local index choice choices=""
  for index in "$@"; do
    choice="${SETUP_TOOLS[index]}"
    if [[ ${SETUP_IS_SELECTED[index]} != true ]]; then
      choice+=" (switch off)"
    elif [[ ${SETUP_IS_REQUIRED[index]} == true ]] && ! tool_is_required "$choice"; then
      choice+=" (required)"
    elif [[ ${SETUP_WAS_IN_CONFIG[index]} == true ]]; then
      continue
    fi
    choices+="${choices:+, }$choice"
  done
  if [[ -n $PICKED_SHELL ]]; then
    choices+="${choices:+, }login shell $PICKED_SHELL"
  fi
  echo "$choices"
}

# Installs the packages of the picked tools in one go, as far as that can be done now.
# See packages/install-packages-together.sh.
#   $@: the places in SETUP_TOOLS of the tool whose turn it is, which is picked, and of
#       the ones after it
install_packages_of_next_picked_tools() {
  local index
  local -a picked_tools=()
  for index in "$@"; do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      picked_tools+=("${SETUP_TOOLS[index]}")
    fi
  done
  install_packages_of_next_tools "${picked_tools[@]}"
}

# Installs and removes the tools as chosen. Ctrl-C stops the whole run, see
# core/run-command.sh.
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
    # This tool and the ones after it.
    CHOICES_TO_PICK_AGAIN="$(print_choices_to_pick_again "${run_order[@]:position-1}")"
    WORK_IN_PROGRESS="${SETUP_TOOLS[index]}"
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      install_packages_of_next_picked_tools "${run_order[@]:position-1}"
    fi
    SOMETHING_CHANGED=false
    show_progress "$position" "${#run_order[@]}" "${SETUP_TOOLS[index]}"
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      set_up_picked_tool "$index" "[$position/${#run_order[@]}]"
    else
      take_down_unpicked_tool "$index" "[$position/${#run_order[@]}]"
    fi
  done
  WORK_IN_PROGRESS=""
  CHOICES_TO_PICK_AGAIN=""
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
  local steps_before="$STEPS_FOR_WAITING_FILES" how_it_went
  if [[ ${SETUP_IS_REQUIRED[$1]} == true ]]; then
    config_list=required
  fi
  if ! set_up_tool "$tool" "$config_list"; then
    print_tool_result "$progress" "$tool: failed (see the messages above)"
    remember_failed_tool "$tool"
    return 0
  fi
  # set_up_tool adds a step for each file that waits for the password manager.
  if [[ $STEPS_FOR_WAITING_FILES != "$steps_before" ]]; then
    how_it_went="$tool: installed"
    if [[ $DRY_RUN == true ]]; then
      how_it_went="Test: $(print_tool_with_version "$tool")"
    fi
    print_tool_result "$progress" "$how_it_went, but not all its files are filled in yet"
    TOOLS_WAITING_FOR_SECRET+="${TOOLS_WAITING_FOR_SECRET:+, }$tool"
    if [[ $SOMETHING_CHANGED == true ]]; then
      FINISHED_WORK+="${FINISHED_WORK:+, }$tool"
    fi
    return 0
  fi
  if [[ $SOMETHING_CHANGED != true ]] && tool_has_hook "$tool" && hook_runs_last "$tool"; then
    print_tool_result "$progress" "$tool: its hook runs at the end"
    TOOLS_WAITING_FOR_HOOK+=" $tool"
    return 0
  fi
  if [[ $SOMETHING_CHANGED != true ]]; then
    print_tool_result "$progress" "$tool: already installed and linked"
    UNCHANGED_TOOL_COUNT=$((UNCHANGED_TOOL_COUNT + 1))
    return 0
  fi
  SET_UP_TOOLS+="${SET_UP_TOOLS:+, }$tool"
  FINISHED_WORK+="${FINISHED_WORK:+, }$tool"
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
  # take_down_tool doesn't set it for every tool.
  PACKAGES_KEPT_FOR_OTHERS=""
  if [[ ${SETUP_REMOVES_PACKAGE[$1]} == true ]]; then
    what_was_done="unlinked and removed"
  elif tool_keeps_its_package "$tool"; then
    what_was_done="unlinked (the package stays: dotyard didn't install it)"
  fi
  if ! take_down_tool "$tool"; then
    print_tool_result "$progress" "$tool: unlinking failed (see the messages above)"
    remember_failed_tool "$tool"
    return 0
  fi
  if [[ -n $PACKAGES_KEPT_FOR_OTHERS ]]; then
    what_was_done="unlinked (kept $PACKAGES_KEPT_FOR_OTHERS: other packages need it)"
  fi
  REMOVED_TOOLS+="${REMOVED_TOOLS:+, }$tool"
  FINISHED_WORK+="${FINISHED_WORK:+, }$tool ($what_was_done)"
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
  if [[ -n $TOOLS_WAITING_FOR_SECRET ]]; then
    print_always "  waiting for a secret: $TOOLS_WAITING_FOR_SECRET"
  fi
  if [[ $UNCHANGED_TOOL_COUNT -gt 0 ]]; then
    print_always "  already right: $UNCHANGED_TOOL_COUNT"
  fi
  if [[ -n $FAILED_TOOLS ]]; then
    print_always "  failed: $FAILED_TOOLS"
  elif [[ $SETUP_FAILED == true ]]; then
    # The login shell, which has its own line above.
    print_always "  not everything worked (see the messages above)"
  fi
}

# Changes the login shell to the one from step 3, and then saves it in dotyard.conf.
# In that order: when the user stops at the password, dotyard.conf doesn't say that it
# was changed. When changing fails, change_login_shell adds a next step for the user.
apply_picked_shell() {
  if [[ -z $PICKED_SHELL ]]; then
    return 0
  fi
  WORK_IN_PROGRESS="the login shell"
  CHOICES_TO_PICK_AGAIN="login shell $PICKED_SHELL"
  # When the user keeps the login shell of now, change_login_shell does nothing.
  if [[ $DRY_RUN == true ]]; then
    print_always "  Test: login shell $PICKED_SHELL"
  elif change_login_shell "$PICKED_SHELL"; then
    print_always "  shell: $PICKED_SHELL is the login shell"
    save_setting shell "$PICKED_SHELL" || SETUP_FAILED=true
  else
    print_always "  shell: the login shell wasn't changed; see the next steps at the end"
    SETUP_FAILED=true
  fi
  WORK_IN_PROGRESS=""
  CHOICES_TO_PICK_AGAIN=""
}

# Runs the hooks with "# run: last", and adds how they went to the result at the end.
# This comes after the login shell, so that a stop in one of them loses no choice.
run_last_hooks_after_setup() {
  local tool
  run_last_hooks "$FAILED_TOOLS"
  # Not quoted on purpose: one word for each tool.
  for tool in $TOOLS_WAITING_FOR_HOOK; do
    # The others are added below.
    if ! list_has_word "${CHANGED_LAST_HOOKS//,/} ${FAILED_LAST_HOOKS//,/}" "$tool"; then
      UNCHANGED_TOOL_COUNT=$((UNCHANGED_TOOL_COUNT + 1))
    fi
  done
  if [[ -n $CHANGED_LAST_HOOKS ]]; then
    SET_UP_TOOLS+="${SET_UP_TOOLS:+, }$CHANGED_LAST_HOOKS"
  fi
  if [[ -n $FAILED_LAST_HOOKS ]]; then
    remember_failed_tool "$FAILED_LAST_HOOKS"
  fi
}
