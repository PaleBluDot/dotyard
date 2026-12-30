# Step 3 of the setup screen: the login shell.

# Prints the shells that can be chosen here, one per line. Nothing when the
# question isn't asked: on Windows, and when dotyard.conf has an answer already.
# --force asks again.
list_shells_to_pick() {
  local shell_name
  if [[ $PLATFORM == windows ]]; then
    return 0
  fi
  if [[ -n $(print_setting shell) && $FORCE != true ]]; then
    return 0
  fi
  for shell_name in $CONF_SHELLS; do
    if tool_is_used_here "$shell_name"; then
      echo "$shell_name"
    fi
  done
}

# Prints the shell that the list starts on: the one in dotyard.conf, or else the
# login shell, or else zsh.
#   $1: the login shell
#   $2 and on: the shells in the list
print_first_shell_to_offer() {
  local login_shell="$1" shell_in_config shell_name
  shift
  shell_in_config="$(print_setting shell)"
  if [[ -n $shell_in_config ]]; then
    echo "$shell_in_config"
    return 0
  fi
  for shell_name in "$@"; do
    if [[ $shell_name == "$login_shell" ]]; then
      echo "$login_shell"
      return 0
    fi
  done
  echo "zsh"
}

# Step 3 with gum. Puts the shell in PICKED_SHELL.
#   $1: the title
#   $2: the shell to start on
#   $3 and on: the shells
# Exit code: gum's.
pick_login_shell_with_gum() {
  local title="$1"
  shift
  PICKED_SHELL="$(pick_one_with_gum "$title (Ctrl-C leaves)" "$@")" || return $?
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

# Step 3: the login shell. Puts it in PICKED_SHELL, and makes it a required tool.
# Exit code: 1 when the user cancelled.
pick_login_shell() {
  local shell_name login_shell first_shell index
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
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_TOOLS[index]} == "$PICKED_SHELL" ]]; then
      SETUP_IS_SELECTED[index]=true
      SETUP_IS_REQUIRED[index]=true
    fi
  done
}
