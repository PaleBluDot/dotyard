# Makes the login shell match the shell setting in dotyard.conf.

# The shells that can be chosen, with spaces between.
SUPPORTED_SHELLS="zsh bash fish"

# Prints the name of the user's login shell, such as zsh. It asks the system's
# list of users, because $SHELL can still be the old one after a change.
print_login_shell() {
  local user_name shell_path=""
  user_name="$(id -un 2>/dev/null || echo "${USER:-}")"
  if command -v getent >/dev/null 2>&1; then
    # Linux. The shell is the seventh field.
    shell_path="$(getent passwd "$user_name" 2>/dev/null | cut -d: -f7 || true)"
  elif command -v dscl >/dev/null 2>&1; then
    # macOS.
    shell_path="$(dscl . -read "/Users/$user_name" UserShell 2>/dev/null | awk '{ print $2 }' || true)"
  fi
  shell_path="${shell_path:-${SHELL:-}}"
  # Only the name, without the folder.
  echo "${shell_path##*/}"
}

# Makes the shell in dotyard.conf the login shell. chsh does that, and asks for
# the user's password. What the user has to do by hand goes to NEXT_STEPS.
# Exit code: 1 when the login shell wasn't changed.
change_login_shell() {
  local wanted_shell shell_path
  wanted_shell="$(print_setting shell)"
  # Windows has no login shell to change.
  if [[ -z $wanted_shell || $PLATFORM == windows ]]; then
    return 0
  fi
  if [[ " $SUPPORTED_SHELLS " != *" $wanted_shell "* ]]; then
    log warn "dotyard.conf: shell: $wanted_shell isn't one of: $SUPPORTED_SHELLS; login shell left as it is"
    return 1
  fi
  if [[ $(print_login_shell) == "$wanted_shell" ]]; then
    log debug "shell: $wanted_shell is already the login shell"
    return 0
  fi
  shell_path="$(command -v "$wanted_shell" 2>/dev/null || true)"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would run: chsh -s ${shell_path:-<path to $wanted_shell>}"
    return 0
  fi
  if [[ -z $shell_path ]]; then
    NEXT_STEPS+="shell: $wanted_shell isn't installed; run: dotyard link $wanted_shell"$'\n'
    return 1
  fi
  # chsh only takes shells from this file. The shell's package adds it there.
  # When it didn't, the user has to do it: it is a system file.
  if ! grep -qx "$shell_path" /etc/shells 2>/dev/null; then
    NEXT_STEPS+="shell: $shell_path isn't in /etc/shells; add it (echo $shell_path | sudo tee -a /etc/shells), then run: chsh -s $shell_path"$'\n'
    return 1
  fi
  print_always "Login shell: $wanted_shell (chsh asks for your password)"
  if ! chsh -s "$shell_path" </dev/tty; then
    NEXT_STEPS+="shell: chsh didn't change the login shell; run: chsh -s $shell_path"$'\n'
    return 1
  fi
  log success "shell: $wanted_shell is the login shell now"
  NEXT_STEPS+="shell: log out and back in to start $wanted_shell"$'\n'
}
