# Step 3 of the setup screen: the login shell, and its line in the summary.

# Prints the shells that can be chosen here, one per line: the ones in the dotfiles repo,
# which dotyard can install, the ones that are installed already, and always the login shell
# of now, so that Enter keeps it. Also when that is one that dotyard can't set, such as sh.
# Nothing on Windows, which has no login shell.
list_shells_to_pick() {
  local shell_name login_shell
  if [[ $PLATFORM == windows ]]; then
    return 0
  fi
  login_shell="$(print_login_shell)"
  if [[ -n $login_shell ]] && ! list_has_word "$CONF_SHELLS" "$login_shell"; then
    echo "$login_shell"
  fi
  for shell_name in $CONF_SHELLS; do
    if [[ $shell_name == "$login_shell" ]]; then
      echo "$shell_name"
    elif tool_is_used_here "$shell_name" &&
      { tool_exists "$shell_name" || print_program_path "$shell_name" >/dev/null; }; then
      echo "$shell_name"
    fi
  done
}

# Prints the shell that the list starts on: the login shell, or the first one in the
# list when the login shell isn't known.
#   $1: the login shell
#   $2 and on: the shells in the list
print_first_shell_to_offer() {
  local login_shell="$1" shell_name
  shift
  for shell_name in "$@"; do
    if [[ $shell_name == "$login_shell" ]]; then
      echo "$login_shell"
      return 0
    fi
  done
  echo "$1"
}

# Step 3 with gum. Puts the shell in PICKED_SHELL.
#   $1: the title
#   $2: the shell to start on
#   $3 and on: the shells
# Exit code: gum's.
pick_login_shell_with_gum() {
  local title="$1"
  shift
  PICKED_SHELL="$(pick_one_with_gum "$title" "$@")" || return $?
}

# Step 3 without gum. Puts the shell in PICKED_SHELL.
#   $1: the title
#   $2: the shell for Enter
#   $3 and on: the shells
# Exit code: 1 when the user wants to leave.
pick_login_shell_by_number() {
  local title="$1" first_shell="$2"
  shift 2
  pick_one_by_number "$title:" "Shell number, Enter = $first_shell, q = leave: " "$first_shell" "$@" || return 1
  PICKED_SHELL="$PICKED_ITEM"
}

# Step 3: the login shell. Another one than now goes in PICKED_SHELL, and becomes a
# required tool. Keeping the one of now changes nothing, so PICKED_SHELL is empty then,
# unless dotyard.conf has another one and can have this one.
# Exit code: 1 when the user cancelled.
pick_login_shell() {
  local shell_name login_shell shell_in_config first_shell index
  local -a shells=()
  PICKED_SHELL=""
  while IFS= read -r shell_name; do
    shells+=("$shell_name")
  done < <(list_shells_to_pick)
  if [[ ${#shells[@]} -eq 0 ]]; then
    return 0
  fi
  login_shell="$(print_login_shell)"
  first_shell="$(print_first_shell_to_offer "$login_shell" "${shells[@]}")"
  print_on_terminal ""
  show_list pick_login_shell_with_gum pick_login_shell_by_number \
    "Login shell${login_shell:+ (now: $login_shell)}" "$first_shell" "${shells[@]}" || return 1
  if [[ $PICKED_SHELL == "$login_shell" ]]; then
    shell_in_config="$(print_setting shell)"
    if [[ -z $shell_in_config || $shell_in_config == "$login_shell" ]] ||
      ! list_has_word "$CONF_SHELLS" "$login_shell"; then
      PICKED_SHELL=""
    fi
    return 0
  fi
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_TOOLS[index]} == "$PICKED_SHELL" ]]; then
      SETUP_IS_SELECTED[index]=true
      SETUP_IS_REQUIRED[index]=true
    fi
  done
}

# Prints the line about the login shell: when it changes, or when dotyard.conf has
# another one than the user kept.
print_login_shell_plan() {
  local login_shell
  if [[ -z $PICKED_SHELL ]]; then
    return 0
  fi
  login_shell="$(print_login_shell)"
  if [[ $PICKED_SHELL == "$login_shell" ]]; then
    print_setup_plan_line "login shell" "stays $PICKED_SHELL (dotyard.conf has $(print_setting shell))"
  else
    print_setup_plan_line "login shell" "$PICKED_SHELL${login_shell:+ (now $login_shell)}"
  fi
}
