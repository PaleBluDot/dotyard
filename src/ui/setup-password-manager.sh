# The step of the setup screen for the password manager: the question, its line in the
# summary, and the work.
#
# The answer is the setting password_manager in dotyard.conf. Once it is there, also when
# it is none, there is no question any more: dotyard config set password_manager changes it.

# The manager that was picked, or none. Empty when there was no question.
PICKED_PASSWORD_MANAGER=""

# Asks which password manager the user has, when dotyard.conf doesn't say it yet. The
# answer counts at once, so that the summary has the right secrets in it.
# Exit code: 1 when the user cancelled.
pick_password_manager() {
  local manager
  local -a managers=(none)
  PICKED_PASSWORD_MANAGER=""
  if [[ -n $(print_setting password_manager) ]]; then
    return 0
  fi
  # Not quoted on purpose: one word for each manager.
  for manager in $PASSWORD_MANAGERS; do
    managers+=("$manager")
  done
  print_on_terminal ""
  show_list pick_password_manager_with_gum pick_password_manager_by_number "${managers[@]}" || return 1
  keep_setting password_manager "$PICKED_PASSWORD_MANAGER"
}

# Asks for the password manager with gum. The list starts on none.
#   $@: the managers
# Exit code: gum's.
pick_password_manager_with_gum() {
  PICKED_PASSWORD_MANAGER="$(pick_one_with_gum "Which password manager do you have?" none "$@")" || return $?
}

# Asks for the password manager without gum. Enter means none.
#   $@: the managers
# Exit code: 1 when the user wants to leave.
pick_password_manager_by_number() {
  pick_one_by_number "Which password manager do you have? It fills in secrets in your configs." \
    "Number, Enter = none, q = leave: " none "$@" || return 1
  PICKED_PASSWORD_MANAGER="$PICKED_ITEM"
}

# Says whether a manager was picked whose program isn't installed.
picked_manager_misses_its_program() {
  [[ -n $PICKED_PASSWORD_MANAGER && $PICKED_PASSWORD_MANAGER != none ]] &&
    ! command -v "$("print_program_for_$PICKED_PASSWORD_MANAGER")" >/dev/null 2>&1
}

# Prints the line about the password manager in the summary.
print_password_manager_plan() {
  local note=""
  if picked_manager_misses_its_program; then
    note=" ($("print_program_for_$PICKED_PASSWORD_MANAGER") isn't installed yet)"
  fi
  print_setup_plan_line "password manager" "$PICKED_PASSWORD_MANAGER$note"
}

# Saves the answer in dotyard.conf. This comes before the tools, because their config files
# can need it.
save_picked_password_manager() {
  if [[ -z $PICKED_PASSWORD_MANAGER ]]; then
    return 0
  fi
  # save_setting writes nothing when the value counts already, and pick_password_manager
  # made it count.
  keep_setting password_manager ""
  if ! save_setting password_manager "$PICKED_PASSWORD_MANAGER"; then
    SETUP_FAILED=true
  fi
}

# Tells the user how to get the program of the picked manager, when it isn't there. This
# comes after the tools, because one of them can install it.
explain_missing_password_program() {
  local install_page=""
  if ! picked_manager_misses_its_program; then
    return 0
  fi
  case "$PICKED_PASSWORD_MANAGER" in
    1password) install_page=" (https://developer.1password.com/docs/cli/get-started)" ;;
  esac
  NEXT_STEPS+="$PICKED_PASSWORD_MANAGER: install $("print_program_for_$PICKED_PASSWORD_MANAGER"), its command line program$install_page, and add your account to it. Then run: dotyard link"$'\n'
}
