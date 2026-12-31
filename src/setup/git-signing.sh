# Sets up how git signs commits on this machine.
#
# Through 1Password's app when it is installed, otherwise through the ssh-agent.
# git's own config can't choose by system, so dotyard writes the choice to
# config/git/local.gitconfig in the dotfiles repo. The gitconfig there includes
# that file, and git ignores it.

# How this machine signs, for messages. Set by set_up_git_signing.
GIT_SIGNING_METHOD=""

# Prints the path of 1Password's signing program, which is different on each
# system. Nothing when it isn't installed.
print_op_ssh_sign_path() {
  local program_path=""
  case "$DOTYARD_OS" in
    linux) program_path="/opt/1Password/op-ssh-sign" ;;
    macos) program_path="/Applications/1Password.app/Contents/MacOS/op-ssh-sign" ;;
    windows) program_path="${LOCALAPPDATA:-$HOME/AppData/Local}/1Password/app/8/op-ssh-sign.exe" ;;
  esac
  if [[ -n $program_path && -x $program_path ]]; then
    echo "$program_path"
  fi
}

# Says whether the gitconfig in the dotfiles repo includes local.gitconfig. Without that,
# the user doesn't let dotyard choose how git signs.
gitconfig_includes_signing_config() {
  grep -qs "local\.gitconfig" "$DOTYARD_REPO/config/git/gitconfig" "$DOTYARD_REPO/config/git/config"
}

# Says whether git can sign through the ssh-agent here: on Linux without the
# 1Password app, when systemd knows an ssh-agent for the user. It can be off, and some
# systems have it without the user asking for it. ssh-add loads the key.
git_signs_through_ssh_agent() {
  [[ $DOTYARD_OS == linux && -z $(print_op_ssh_sign_path) ]] &&
    command -v systemctl >/dev/null 2>&1 &&
    systemctl --user cat ssh-agent.socket >/dev/null 2>&1
}

# Prints the config for signing through 1Password.
#   $1: the path of 1Password's signing program
print_op_signing_config() {
  printf '%s\n' \
    "# GENERATED FILE: do not edit. dotfiles writes this for this machine's OS." \
    "# 1Password's ssh signing helper; its path differs per OS." \
    '[gpg "ssh"]' \
    "	program = $1"
}

# Prints the config for signing through the ssh-agent. It has only comments,
# because git does this when nothing else is set.
print_agent_signing_config() {
  printf '%s\n' \
    "# GENERATED FILE: do not edit. dotfiles writes this for this machine's OS." \
    "# No 1Password app here: git signs with its default, ssh-keygen, through the" \
    "# systemd ssh-agent (~/.config/dotyard/hooks/ssh.sh turns it on; sshkeys" \
    "# loads the key)."
}

# Checks that writing local.gitconfig can't change a file somewhere else. A
# dotfiles repo can come from somebody else and have links in it, and writing to a
# link changes the file it points to.
#   $1: the full path of local.gitconfig
#   $2: the same path for messages
# Exit code: 1 when it must not be written, after reporting a failed check.
check_signing_config_can_be_written() {
  local config_file="$1" shown_file="$2"
  # -L is also true for a link to nothing.
  if [[ -L $config_file ]]; then
    report_failed_check "git signing: $shown_file in the dotfiles repo is a link, so writing it would change another file; look at where it points, remove the link, then run doctor again"
    return 1
  fi
  if ! is_inside_dotfiles_repo "$(dirname "$config_file")"; then
    report_failed_check "git signing: the folder of $shown_file is a link to a place outside the dotfiles repo, so it isn't written; put a real folder there, then run doctor again"
    return 1
  fi
}

# Says whether local.gitconfig may be written: it isn't there, or it is exactly what
# dotyard wrote before. Anything else has lines of the user in it, and can be the only
# copy, because git ignores this file.
#   $1: the full path of local.gitconfig
signing_config_may_be_replaced() {
  local file_text program_path
  if [[ ! -e $1 ]]; then
    return 0
  fi
  file_text="$(cat "$1" 2>/dev/null)" || return 1
  if [[ $file_text == "$(print_agent_signing_config)" ]]; then
    return 0
  fi
  # The path of 1Password's program can be another one than now. It is the end of the file:
  # with a line of the user after it, the text here has a line break in it.
  program_path="${file_text##*program = }"
  [[ $program_path != *$'\n'* && ($program_path == */op-ssh-sign || $program_path == */op-ssh-sign.exe) &&
    $file_text == "$(print_op_signing_config "$program_path")" ]]
}

# For a local.gitconfig of the user's own: says which lines to add for signing through
# 1Password. Says nothing when the file has a signing program that is there, or when
# this machine signs through the ssh-agent, which needs no lines.
#   $1: the full path of local.gitconfig
#   $2: the same path for messages
explain_own_signing_config() {
  local program_path own_program
  program_path="$(print_op_ssh_sign_path)"
  # -C: the folder that dotyard runs in can be a repo that git can't open.
  own_program="$(safe_git -C "$DOTYARD_REPO" config --file "$1" gpg.ssh.program 2>/dev/null)" || own_program=""
  if [[ -z $program_path || -x $own_program ]]; then
    log debug "git signing: $2 is the user's own; left it alone"
    return 0
  fi
  # git also reads a section and its key on one line.
  log warn "git signing: $2 in the dotfiles repo has lines of your own, so dotyard leaves it alone; to sign with 1Password, add this line to it: [gpg \"ssh\"] program = $program_path"
}

# Writes local.gitconfig when it is missing or has an older text of dotyard in it, and
# sets GIT_SIGNING_METHOD. A file with lines of the user stays as it is.
# Exit code: 1 when this machine can't sign, or when the file must not or can't be
# written.
set_up_git_signing() {
  local program_path signing_config shown_file="config/git/local.gitconfig"
  local config_file="$DOTYARD_REPO/$shown_file"
  program_path="$(print_op_ssh_sign_path)"
  if [[ -n $program_path ]]; then
    GIT_SIGNING_METHOD="op-ssh-sign for $DOTYARD_OS"
    signing_config="$(print_op_signing_config "$program_path")"
  elif git_signs_through_ssh_agent; then
    GIT_SIGNING_METHOD="ssh-keygen through the ssh-agent, no 1Password app here; sshkeys loads the key"
    signing_config="$(print_agent_signing_config)"
  else
    log warn "git signing: the 1Password app isn't installed here, so dotyard sets nothing up for signing. Signing in another way still works"
    return 1
  fi

  # Before the file is read: a link must not be followed for that either.
  check_signing_config_can_be_written "$config_file" "$shown_file" || return 1
  if [[ -f $config_file && $(cat "$config_file") == "$signing_config" ]]; then
    log debug "git signing: $shown_file is up to date"
    return 0
  fi
  if ! signing_config_may_be_replaced "$config_file"; then
    explain_own_signing_config "$config_file" "$shown_file"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would write $shown_file ($GIT_SIGNING_METHOD)"
    return 0
  fi
  if ! printf '%s\n' "$signing_config" >"$config_file"; then
    report_failed_check "git signing: couldn't write $shown_file in the dotfiles repo; check its permissions and the free space, then run doctor again"
    return 1
  fi
  log success "git signing: wrote $shown_file ($GIT_SIGNING_METHOD)"
}
