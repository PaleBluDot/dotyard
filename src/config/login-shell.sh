# Makes the login shell match shell: under settings: in config.yml.

SUPPORTED_SHELLS="zsh bash fish"

# The login shell's name (zsh, bash, …) from the user database; $SHELL
# when that can't be read.
print_login_shell() {
  local user path=""
  user="$(id -un 2>/dev/null || echo "${USER:-}")"
  if command -v getent >/dev/null 2>&1; then
    path="$(getent passwd "$user" 2>/dev/null | cut -d: -f7 || true)"
  elif command -v dscl >/dev/null 2>&1; then
    path="$(dscl . -read "/Users/$user" UserShell 2>/dev/null | awk '{ print $2 }' || true)"
  fi
  path="${path:-${SHELL:-}}"
  echo "${path##*/}"
}

# Make settings.shell the login shell with chsh (it asks for the password).
# /etc/shells is left alone: the package adds the shell there, and when it
# didn't, that's a next step. Windows has no login shell to change.
# Returns 1 when the shell wasn't changed (the next step says why).
change_login_shell() {
  local shell path
  shell="$(print_setting shell)"
  if [[ -z $shell || $PLATFORM == windows ]]; then
    return 0
  fi
  if [[ " $SUPPORTED_SHELLS " != *" $shell "* ]]; then
    log warn "settings.shell: $shell isn't one of: $SUPPORTED_SHELLS; login shell left as it is"
    return 1
  fi
  if [[ $(print_login_shell) == "$shell" ]]; then
    log debug "shell: $shell is already the login shell"
    return 0
  fi
  path="$(command -v "$shell" 2>/dev/null || true)"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would run: chsh -s ${path:-<path to $shell>}"
    return 0
  fi
  if [[ -z $path ]]; then
    NEXT_STEPS+="shell: $shell isn't installed; run: dotyard link $shell"$'\n'
    return 1
  fi
  if ! grep -qx "$path" /etc/shells 2>/dev/null; then
    NEXT_STEPS+="shell: $path isn't in /etc/shells; add it (echo $path | sudo tee -a /etc/shells), then run: chsh -s $path"$'\n'
    return 1
  fi
  print_always "Login shell: $shell (chsh asks for your password)"
  if ! chsh -s "$path" </dev/tty; then
    NEXT_STEPS+="shell: chsh didn't change the login shell; run: chsh -s $path"$'\n'
    return 1
  fi
  log success "shell: $shell is the login shell now"
  NEXT_STEPS+="shell: log out and back in to start $shell"$'\n'
}
