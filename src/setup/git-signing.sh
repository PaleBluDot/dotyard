# Sets up how git signs commits on this machine.
#
# Through 1Password's app when it is installed, otherwise through the
# ssh-agent. The choice is written to config/git/local.gitconfig in the
# dotfiles repo, which git ignores.

# Git signs commits through 1Password's op-ssh-sign, whose path differs per
# OS, and git's own config can't choose by OS. So dotyard writes the path
# for this machine into config/git/local.gitconfig (included by gitconfig,
# gitignored), and rewrites it when it's missing or wrong.
print_op_ssh_sign_path() {
  local helper=""
  case "$DOTYARD_OS" in
    linux)   helper="/opt/1Password/op-ssh-sign" ;;
    macos)   helper="/Applications/1Password.app/Contents/MacOS/op-ssh-sign" ;;
    windows) helper="${LOCALAPPDATA:-$HOME/AppData/Local}/1Password/app/8/op-ssh-sign.exe" ;;
  esac
  if [[ -n $helper && -x $helper ]]; then
    echo "$helper"
  fi
}

# Linux without the 1Password app (no desktop): git signs with ssh-keygen,
# git's default, through the systemd user ssh-agent that hooks/ssh.sh turns
# on and the sshkeys function fills from 1Password. True when that's how
# this machine signs.
git_signs_through_ssh_agent() {
  [[ $DOTYARD_OS == linux && -z $(print_op_ssh_sign_path) ]] &&
    command -v systemctl >/dev/null 2>&1 &&
    systemctl --user cat ssh-agent.socket >/dev/null 2>&1
}

# How this machine signs, for doctor's line: set by set_up_git_signing.
GIT_SIGNING_HOW=""
set_up_git_signing() {
  local helper want how file="$DOTYARD_REPO/config/git/local.gitconfig"
  helper="$(print_op_ssh_sign_path)"
  if [[ -n $helper ]]; then
    how="op-ssh-sign for $DOTYARD_OS"
    want="$(printf '%s\n' \
      "# GENERATED FILE: do not edit. dotfiles writes this for this machine's OS." \
      "# 1Password's ssh signing helper; its path differs per OS." \
      '[gpg "ssh"]' \
      "	program = $helper")"
  elif git_signs_through_ssh_agent; then
    # No program line: git's default (ssh-keygen) signs through the agent.
    how="ssh-keygen through the ssh-agent, no 1Password app here; sshkeys loads the key"
    want="$(printf '%s\n' \
      "# GENERATED FILE: do not edit. dotfiles writes this for this machine's OS." \
      "# No 1Password app here: git signs with its default, ssh-keygen, through the" \
      "# systemd ssh-agent (hooks/ssh.sh turns it on; sshkeys loads the key).")"
  else
    log warn "git signing: 1Password's op-ssh-sign isn't installed here, so commits can't be signed until it is"
    return 1
  fi
  GIT_SIGNING_HOW="$how"
  if [[ -f $file && $(cat "$file") == "$want" ]]; then
    log debug "git signing: ${file#"$DOTYARD_REPO"/} is up to date"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would write ${file#"$DOTYARD_REPO"/} ($how)"
    return 0
  fi
  printf '%s\n' "$want" >"$file"
  log success "git signing: wrote ${file#"$DOTYARD_REPO"/} ($how)"
}
