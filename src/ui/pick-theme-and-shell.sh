# Steps 3 and 4 of the setup screen: the theme and the login shell.

# Step 3: the theme. Puts it in PICKED_THEME, or nothing to keep the current
# one.
# Exit code: 1 when the user cancelled.
pick_theme() {
  local theme theme_now="" now_text no_theme_row="no theme"
  local -a themes=()
  PICKED_THEME=""
  while IFS= read -r theme; do
    themes+=("$theme")
    if [[ $theme == "$(print_current_theme)" ]]; then
      theme_now="$theme"
    fi
  done < <(list_themes)
  if [[ ${#themes[@]} -eq 0 ]]; then
    return 0
  fi
  now_text="${theme_now:+ (now: $theme_now)}"
  print_always ""
  if can_use_gum; then
    # gum always picks a row, so without a current theme there has to be one for
    # no theme.
    if [[ -z $theme_now ]]; then
      themes=("$no_theme_row" "${themes[@]}")
    fi
    PICKED_THEME="$(pick_one_with_gum "Theme$now_text (keys below)" "$theme_now" "${themes[@]}")" || return 1
  else
    pick_one_by_number "Theme$now_text:" "Theme number, Enter = keep ${theme_now:-as it is}, q = leave: " "" "${themes[@]}" || return 1
    PICKED_THEME="$PICKED_ITEM"
  fi
  # Nothing to do for no theme, or for the theme that is there already.
  if [[ $PICKED_THEME == "$no_theme_row" || $PICKED_THEME == "$theme_now" ]]; then
    PICKED_THEME=""
  fi
}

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
  for shell_name in $SUPPORTED_SHELLS; do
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

# Step 4: the login shell. Puts it in PICKED_SHELL, and makes it a required tool.
# Exit code: 1 when the user cancelled.
pick_login_shell() {
  local shell_name login_shell first_shell now_text index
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
  now_text="${login_shell:+ (now: $login_shell)}"
  print_always ""
  if can_use_gum; then
    PICKED_SHELL="$(pick_one_with_gum "Login shell$now_text (keys below)" "$first_shell" "${shells[@]}")" || return 1
  else
    pick_one_by_number "Login shell$now_text:" "Shell number, Enter = $first_shell, q = leave: " "$first_shell" "${shells[@]}" || return 1
    PICKED_SHELL="$PICKED_ITEM"
  fi
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_TOOLS[index]} == "$PICKED_SHELL" ]]; then
      SETUP_IS_SELECTED[index]=true
      SETUP_IS_REQUIRED[index]=true
    fi
  done
}
