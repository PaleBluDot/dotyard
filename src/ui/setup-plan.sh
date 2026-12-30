# Shows what the setup screen is going to do, and asks one question to go on.
#
# Nothing is changed here.

# The tools in each line of the summary, with commas between. Set by
# sort_tools_into_setup_plan.
PLAN_TO_INSTALL=""
PLAN_TO_LINK=""
PLAN_TO_RUN_HOOK=""
PLAN_TO_REMOVE=""   # unlink, and remove the package that dotyard installed
PLAN_TO_UNLINK=""   # only unlink: dotyard didn't install a package for it
PLAN_TO_REQUIRE=""   # not required yet
PLAN_TO_ADD=""       # only their name goes in dotyard.conf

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
  local tool="${SETUP_TOOLS[$1]}" has_work=false
  if [[ -n $(print_tool_package "$tool") ]] && ! tool_is_installed "$tool"; then
    PLAN_TO_INSTALL+="${PLAN_TO_INSTALL:+, }$tool"
    has_work=true
  fi
  if ! tool_is_linked "$tool" || tool_misses_a_clone "$tool"; then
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
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      add_picked_tool_to_plan "$index"
    elif [[ ${SETUP_WAS_IN_CONFIG[index]} != true ]]; then
      continue
    elif [[ -n $(join_packages_to_remove "${SETUP_TOOLS[index]}") ]]; then
      PLAN_TO_REMOVE+="${PLAN_TO_REMOVE:+, }${SETUP_TOOLS[index]}"
    else
      PLAN_TO_UNLINK+="${PLAN_TO_UNLINK:+, }${SETUP_TOOLS[index]}"
    fi
  done
}

# Prints one line of the summary. Nothing when there is nothing in it.
#   $1: what will be done
#   $2: what it is done for
print_setup_plan_line() {
  if [[ -n $2 ]]; then
    print_always "$(printf '  %-20s %s' "$1:" "$2")"
  fi
}

# Shows the summary.
# Exit code: 1 when there is nothing to do, after saying so.
show_setup_plan() {
  sort_tools_into_setup_plan
  print_always ""
  if [[ -z $PLAN_TO_INSTALL$PLAN_TO_LINK$PLAN_TO_RUN_HOOK$PLAN_TO_REMOVE$PLAN_TO_UNLINK$PLAN_TO_REQUIRE$PLAN_TO_ADD$PICKED_THEME$PICKED_SHELL ]]; then
    print_always "Everything is already the way you want it; nothing changed."
    return 1
  fi
  print_always "This will happen:"
  print_setup_plan_line "install" "$PLAN_TO_INSTALL"
  print_setup_plan_line "link" "$PLAN_TO_LINK"
  print_setup_plan_line "run your hook" "$PLAN_TO_RUN_HOOK"
  print_setup_plan_line "unlink and remove" "$PLAN_TO_REMOVE"
  print_setup_plan_line "only unlink" "$PLAN_TO_UNLINK"
  print_setup_plan_line "make required" "$PLAN_TO_REQUIRE"
  print_setup_plan_line "add to dotyard.conf" "$PLAN_TO_ADD"
  print_setup_plan_line "theme" "$PICKED_THEME"
  print_setup_plan_line "login shell" "$PICKED_SHELL"
}

# Asks whether to go on. Not in a dry run, which changes nothing, and not with
# --force, which means no questions.
# Exit code: 1 when the answer is no.
confirm_setup_plan() {
  if [[ $DRY_RUN == true || $FORCE == true ]]; then
    return 0
  fi
  print_always ""
  ask_yes_or_no "Go on?"
}
