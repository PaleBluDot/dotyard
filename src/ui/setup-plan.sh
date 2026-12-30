# Shows what the setup screen is going to do, and asks one question to go on.
#
# Nothing is changed here.

# The tools in each line of the summary, with commas between. Set by
# sort_tools_into_setup_plan.
PLAN_TO_INSTALL=""
PLAN_TO_LINK=""
PLAN_TO_RUN_HOOK=""
PLAN_TO_REMOVE=""    # unlink, and remove the package that dotyard installed
PLAN_TO_UNLINK=""    # only unlink: dotyard didn't install a package for it
PLAN_TO_REQUIRE=""   # not required yet
PLAN_TO_ADD=""       # only their name goes in dotyard.conf
PLAN_TO_TAKE_OFF=""  # only their name goes off dotyard.conf: removed outside dotyard

# The tools that need root for a package or a system file, with commas between. Set
# by sort_tools_into_setup_plan.
PLAN_NEEDS_ROOT=""

# Says whether a tool has a clone that isn't there yet.
#   $1: the tool
tool_misses_a_clone() {
  local destination
  # The first part of each line is the address of the repo.
  while IFS=$'\t' read -r _ destination; do
    if [[ ! -d $HOME/$destination/.git ]]; then
      return 0
    fi
  done < <(list_tool_clones "$1")
  return 1
}

# Puts one picked tool in the lines of the summary where it belongs.
#   $1: its place in SETUP_TOOLS
add_picked_tool_to_plan() {
  local tool="${SETUP_TOOLS[$1]}" has_work=false needs_root=false changes_system_files=false
  set_tool_package "$tool"
  if [[ -n $TOOL_PACKAGE && ${SETUP_IS_INSTALLED[$1]} != true ]]; then
    PLAN_TO_INSTALL+="${PLAN_TO_INSTALL:+, }$tool"
    has_work=true
    if package_manager_uses_root "$TOOL_PACKAGE_MANAGER"; then
      needs_root=true
    fi
  fi
  if system_files_would_change "$tool" link; then
    changes_system_files=true
    needs_root=true
  fi
  if [[ $changes_system_files == true || ${SETUP_IS_LINKED[$1]} != true ]] || tool_misses_a_clone "$tool"; then
    PLAN_TO_LINK+="${PLAN_TO_LINK:+, }$tool"
    has_work=true
  fi
  if tool_has_hook "$tool"; then
    PLAN_TO_RUN_HOOK+="${PLAN_TO_RUN_HOOK:+, }$tool"
    has_work=true
  fi
  if [[ ${SETUP_IS_REQUIRED[$1]} == true ]] && ! tool_is_required "$tool"; then
    PLAN_TO_REQUIRE+="${PLAN_TO_REQUIRE:+, }$tool"
    has_work=true
  fi
  if [[ $has_work != true && ${SETUP_WAS_IN_CONFIG[$1]} != true ]]; then
    PLAN_TO_ADD+="${PLAN_TO_ADD:+, }$tool"
  fi
  if [[ $needs_root == true ]]; then
    PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }$tool"
  fi
}

# Puts one tool that was switched off in the lines of the summary where it belongs.
#   $1: its place in SETUP_TOOLS
# Sets: SETUP_REMOVES_PACKAGE for the tool.
add_unpicked_tool_to_plan() {
  local tool="${SETUP_TOOLS[$1]}" needs_root=false manager
  if [[ -n $(join_packages_to_remove "$tool") ]]; then
    SETUP_REMOVES_PACKAGE[$1]=true
    PLAN_TO_REMOVE+="${PLAN_TO_REMOVE:+, }$tool"
    # The first part of each line is the package manager.
    while read -r manager _; do
      if package_manager_uses_root "$manager"; then
        needs_root=true
      fi
    done <<<"$(list_remembered_packages "$tool")"
  else
    PLAN_TO_UNLINK+="${PLAN_TO_UNLINK:+, }$tool"
  fi
  if [[ $needs_root == true ]] || system_files_would_change "$tool" unlink; then
    PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }$tool"
  fi
}

# Fills the PLAN_ variables from the lists in setup-screen.sh.
sort_tools_into_setup_plan() {
  local index
  PLAN_TO_INSTALL=""
  PLAN_TO_LINK=""
  PLAN_TO_RUN_HOOK=""
  PLAN_TO_REMOVE=""
  PLAN_TO_UNLINK=""
  PLAN_TO_REQUIRE=""
  PLAN_TO_ADD=""
  PLAN_TO_TAKE_OFF=""
  PLAN_NEEDS_ROOT=""
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      add_picked_tool_to_plan "$index"
    elif [[ ${SETUP_WAS_IN_CONFIG[index]} == true ]]; then
      add_unpicked_tool_to_plan "$index"
    elif is_line_in_list "${SETUP_TOOLS[index]}" "$REMOVED_TOOL_NAMES"; then
      PLAN_TO_TAKE_OFF+="${PLAN_TO_TAKE_OFF:+, }${SETUP_TOOLS[index]}"
    fi
  done
}

# Prints one line of the summary. Nothing when there is nothing in it.
#   $1: what will be done
#   $2: what it is done for
print_setup_plan_line() {
  if [[ -n $2 ]]; then
    print_on_terminal "$(printf '  %-24s %s' "$1:" "$2")"
  fi
}

# Shows the summary.
# Exit code: 1 when there is nothing to do, after saying so.
show_setup_plan() {
  local old_config=""
  # There is only an old config to take over as long as there is no dotyard.conf.
  if [[ -n $OLD_CONFIG_ORIGIN ]]; then
    old_config="$OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
  fi
  sort_tools_into_setup_plan
  if [[ -z $PLAN_TO_INSTALL$PLAN_TO_LINK$PLAN_TO_RUN_HOOK$PLAN_TO_REMOVE$PLAN_TO_UNLINK$PLAN_TO_REQUIRE$PLAN_TO_ADD$PLAN_TO_TAKE_OFF$old_config$PICKED_SHELL ]]; then
    print_always ""
    print_always "Everything is already the way you want it; nothing changed."
    return 1
  fi
  print_on_terminal ""
  print_on_terminal "This will happen:"
  print_setup_plan_line "install" "$PLAN_TO_INSTALL"
  print_setup_plan_line "link" "$PLAN_TO_LINK"
  print_setup_plan_line "run your hook" "$PLAN_TO_RUN_HOOK"
  print_setup_plan_line "unlink and remove" "$PLAN_TO_REMOVE"
  print_setup_plan_line "only unlink" "$PLAN_TO_UNLINK"
  print_setup_plan_line "make required" "$PLAN_TO_REQUIRE"
  print_setup_plan_line "add to dotyard.conf" "$PLAN_TO_ADD"
  print_setup_plan_line "take off dotyard.conf" "$PLAN_TO_TAKE_OFF${PLAN_TO_TAKE_OFF:+ (not installed any more)}"
  print_setup_plan_line "take over settings from" "$old_config"
  print_setup_plan_line "login shell" "$PICKED_SHELL"
}

# Asks whether to go on. Not in a dry run, which changes nothing, and not with
# --force, which means no questions.
# Exit code: 1 when the answer is no.
confirm_setup_plan() {
  if [[ $DRY_RUN == true || $FORCE == true ]]; then
    return 0
  fi
  print_on_terminal ""
  ask_yes_or_no "Go on?"
}
