# dotyard doctor fix: repairs what the checks of doctor found.
#
# The checks run once to make the list of repairs. After one question, the repairs run,
# and then the checks run again. So a problem only counts as repaired when it is really
# gone, and what is left for the user is what is still wrong at the end.

# The repairs that didn't fail, one description per line. Set by run_repairs.
FINISHED_REPAIRS=""

# true once sudo was refused. The repairs that need it are then skipped.
SUDO_WAS_REFUSED=false

# Runs dotyard doctor fix.
# Exit code: stops the run with 1 when there is still a problem, also in a dry run.
fix_problems() {
  # Only warnings show. The problems come in lists.
  QUIET=true
  run_doctor_checks
  QUIET=false
  if [[ ${#REPAIR_FUNCTIONS[@]} -eq 0 ]]; then
    print_always "There is nothing that dotyard doctor fix can repair."
    finish_fix
    return 0
  fi

  print_always "dotyard doctor fix repairs:"
  print_as_list "${REPAIR_DESCRIPTIONS[@]}"
  # Before the question, so that a no or no terminal doesn't hide them. With --force
  # there is no question, and the end of the run shows them.
  if [[ $FORCE != true || $DRY_RUN == true ]]; then
    show_problems_for_user
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, nothing changed"
    exit 1
  fi
  ask_to_repair
  run_repairs
  save_tools_after_repairs

  # The second time, only the result counts. The warnings were shown already.
  QUIET=true
  run_doctor_checks 2>/dev/null
  QUIET=false
  show_finished_repairs
  finish_fix
}

# Shows the repairs that worked: they didn't fail, and the checks don't find the problem
# any more.
show_finished_repairs() {
  local description problems_left title_is_shown=false
  problems_left="$(printf '%s\n' ${REPAIR_DESCRIPTIONS[@]+"${REPAIR_DESCRIPTIONS[@]}"})"
  while IFS= read -r description; do
    if [[ -z $description ]] || is_line_in_list "$description" "$problems_left"; then
      continue
    fi
    if [[ $title_is_shown == false ]]; then
      print_always "Repaired:"
      title_is_shown=true
    fi
    print_as_list "$description"
  done <<<"$FINISHED_REPAIRS"
}

# Saves which tools are installed now, so that dotyard sees it when the user removes one
# later. A tool that was removed without dotyard stays in the list: without that, doctor
# would forget that the user removed it, and install it again.
save_tools_after_repairs() {
  local installed_now removed_tools
  if [[ $MANIFEST_IS_VALID != true || $CONFIG_HAS_MISTAKES == true || ! -f $DOTYARD_CONFIG ]]; then
    return 0
  fi
  # When looking fails, the list isn't complete, and the old one is better.
  installed_now="$(list_installed_tools)" || return 0
  removed_tools="$(list_tools_removed_outside_dotyard "$installed_now")" || return 0
  write_tool_list_file "$INSTALLED_TOOLS_FILE" "$installed_now${removed_tools:+$'\n'$removed_tools}"
}

# Prints each text on a line of its own, as a list.
#   $@: the texts
print_as_list() {
  local list_item
  for list_item in "$@"; do
    print_always "  - $list_item"
  done
}

# Asks once whether everything in the list may be repaired. Not with --force. Stops the
# run with exit code 1 when it may not.
ask_to_repair() {
  if [[ $FORCE == true ]]; then
    return 0
  fi
  if ! has_terminal; then
    log error "nothing changed, because there is no terminal to ask on; to repair this without a question, add --force"
    exit 1
  fi
  if ! ask_yes_or_no "Repair this?"; then
    log warn "nothing changed"
    exit 1
  fi
}

# Runs every repair in the list. One that fails says why, and doesn't stop the others.
run_repairs() {
  local index description finished_before first_argument second_argument third_argument
  # The user has said yes to the list, so link doesn't ask again. And --force only skips
  # the question here: for link it would also mean no backups. When a file appears in the
  # way of a link after all, it gets a backup.
  YES_COVERS_ALL_QUESTIONS=true
  FORCE=false
  ask_sudo_password_for_repairs
  for index in "${!REPAIR_FUNCTIONS[@]}"; do
    if [[ $SUDO_WAS_REFUSED == true ]] && repair_needs_root "$index"; then
      continue
    fi
    description="${REPAIR_DESCRIPTIONS[index]}"
    # For the message after Ctrl-C. A repair can change both of these itself.
    WORK_IN_PROGRESS="$description"
    finished_before="$FINISHED_WORK"
    IFS="$CONF_SEPARATOR" read -r first_argument second_argument third_argument <<<"${REPAIR_ARGUMENTS[index]}"
    if "${REPAIR_FUNCTIONS[index]}" "$first_argument" "$second_argument" "$third_argument"; then
      FINISHED_WORK="${finished_before:+$finished_before, }$description"
      FINISHED_REPAIRS+="$description"$'\n'
    fi
  done
  WORK_IN_PROGRESS=""
}

# Says whether a repair needs root.
#   $1: its place in the lists of repairs
repair_needs_root() {
  # The first argument is the tool, or the font.
  local tool_or_font destination
  IFS="$CONF_SEPARATOR" read -r tool_or_font _ destination <<<"${REPAIR_ARGUMENTS[$1]}"
  case "${REPAIR_FUNCTIONS[$1]}" in
    repair_missing_git) package_manager_uses_root "$PKG_MANAGER" ;;
    repair_tool_package)
      set_tool_package "$tool_or_font"
      package_manager_uses_root "$TOOL_PACKAGE_MANAGER"
      ;;
    repair_missing_font) font_needs_root "$tool_or_font" ;;
    # Only a system file has a full path.
    repair_link) [[ $destination == /* ]] ;;
    *) return 1 ;;
  esac
}

# Asks for the sudo password once, before the first repair, when a repair needs it.
# Sets: SUDO_WAS_REFUSED.
ask_sudo_password_for_repairs() {
  local index
  if [[ $EUID -eq 0 ]]; then
    return 0
  fi
  for index in "${!REPAIR_FUNCTIONS[@]}"; do
    if repair_needs_root "$index"; then
      if ! ask_sudo_password_because "packages, fonts or system files to install"; then
        SUDO_WAS_REFUSED=true
        log error "sudo was refused, so the repairs that need it are skipped; they need a user who may use sudo"
      fi
      return 0
    fi
  done
}

# Shows the problems that only the user can solve.
show_problems_for_user() {
  local problem
  if [[ -z $PROBLEMS_FOR_USER ]]; then
    return 0
  fi
  print_always "Left for you:"
  while IFS= read -r problem; do
    log error "$problem"
  done <<<"${PROBLEMS_FOR_USER%$'\n'}"
  if [[ $REPO_IS_UNKNOWN == true ]]; then
    print_ways_to_get_repo >&2
  fi
}

# Shows what is still wrong at the end of doctor fix. Stops the run with exit code 1 when
# there is something.
finish_fix() {
  local tool_name="${DOCTOR_TOOL:+ $DOCTOR_TOOL}" description
  for description in ${REPAIR_DESCRIPTIONS[@]+"${REPAIR_DESCRIPTIONS[@]}"}; do
    log error "not repaired: $description. The messages above say why; then run dotyard doctor fix$tool_name again"
  done
  show_problems_for_user
  print_next_steps
  if [[ $FAILED_CHECKS -gt 0 ]]; then
    log error "doctor fix$tool_name: $(print_problem_count "$FAILED_CHECKS") left"
    exit 1
  fi
  if [[ $CONFIG_IS_NOT_LINKED == true ]]; then
    log info "doctor fix$tool_name: no errors left, but a config isn't linked; see the warning above"
  else
    log unchanged "doctor fix$tool_name: no problems left"
  fi
}
