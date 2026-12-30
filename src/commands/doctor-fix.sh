# dotyard doctor fix: repairs what the checks of doctor found.
#
# The checks run once to make the list of repairs. After one question, the repairs run,
# and then the checks run again. So a problem only counts as repaired when it is really
# gone, and what is left for the user is what is still wrong at the end.

# Runs dotyard doctor fix.
# Exit code: stops the run with 1 when there is still a problem.
fix_problems() {
  local description repaired_descriptions=""
  local -a wanted_repairs=()
  # Only warnings show. The problems come in lists.
  QUIET=true
  run_doctor_checks
  QUIET=false
  if [[ ${#REPAIR_FUNCTIONS[@]} -eq 0 ]]; then
    print_always "There is nothing that dotyard doctor fix can repair."
    finish_fix
    return 0
  fi

  wanted_repairs=("${REPAIR_DESCRIPTIONS[@]}")
  print_always "dotyard doctor fix repairs:"
  print_as_list "${wanted_repairs[@]}"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, nothing changed"
    show_problems_for_user
    return 0
  fi
  ask_to_repair
  run_repairs

  # The second time, only the result counts. The warnings were shown already.
  QUIET=true
  run_doctor_checks 2>/dev/null
  QUIET=false
  for description in "${wanted_repairs[@]}"; do
    if ! is_line_in_list "$description" "$(printf '%s\n' ${REPAIR_DESCRIPTIONS[@]+"${REPAIR_DESCRIPTIONS[@]}"})"; then
      repaired_descriptions+="$description"$'\n'
    fi
  done
  if [[ -n $repaired_descriptions ]]; then
    print_always "Repaired:"
    while IFS= read -r description; do
      print_as_list "$description"
    done <<<"${repaired_descriptions%$'\n'}"
  fi
  finish_fix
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
  local index first_argument second_argument third_argument
  # The user has said yes to the list, so link doesn't ask again. And --force only skips
  # the question here: for link it would also mean no backups. When a file appears in the
  # way of a link after all, it gets a backup.
  YES_COVERS_ALL_QUESTIONS=true
  FORCE=false
  ask_sudo_password_for_repairs
  for index in "${!REPAIR_FUNCTIONS[@]}"; do
    # For the message after Ctrl-C.
    WORK_IN_PROGRESS="${REPAIR_DESCRIPTIONS[index]}"
    IFS="$CONF_SEPARATOR" read -r first_argument second_argument third_argument <<<"${REPAIR_ARGUMENTS[index]}"
    if "${REPAIR_FUNCTIONS[index]}" "$first_argument" "$second_argument" "$third_argument"; then
      FINISHED_WORK="${FINISHED_WORK:+$FINISHED_WORK, }$WORK_IN_PROGRESS"
    fi
  done
  WORK_IN_PROGRESS=""
}

# Asks for the sudo password before the first repair, when a system file is missing.
# Stops the run with exit code 1 when sudo is refused.
ask_sudo_password_for_repairs() {
  local index tool destination
  local -a tools_with_system_files=()
  for index in "${!REPAIR_FUNCTIONS[@]}"; do
    if [[ ${REPAIR_FUNCTIONS[index]} == repair_link ]]; then
      IFS="$CONF_SEPARATOR" read -r tool _ destination <<<"${REPAIR_ARGUMENTS[index]}"
      # Only a system file has a full path.
      if [[ $destination == /* ]]; then
        tools_with_system_files+=("$tool")
      fi
    fi
  done
  if [[ ${#tools_with_system_files[@]} -gt 0 ]]; then
    ask_sudo_password link "${tools_with_system_files[@]}"
  fi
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
  log unchanged "doctor fix$tool_name: no problems left"
}
