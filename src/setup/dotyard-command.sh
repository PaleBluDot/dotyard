# Looks after the dotyard command, ~/.local/bin/dotyard.
#
# For doctor: checks and repairs the link, and says how to put its folder on
# PATH. install-release.sh makes the link the first time.

# The link that makes the dotyard command work. The old command, "dotfiles",
# belongs to the dotfiles repo's own script and is left alone.
DOTYARD_COMMAND_LINK="$HOME/.local/bin/dotyard"

# true once this run has checked that ~/.local/bin is on PATH.
COMMAND_FOLDER_CHECKED=false

# Says how to put ~/.local/bin on PATH when it isn't. Changes no files. Does
# this only once per run.
check_command_folder_on_path() {
  local startup_file
  if [[ $COMMAND_FOLDER_CHECKED == true ]]; then
    return 0
  fi
  COMMAND_FOLDER_CHECKED=true
  # The colons on both sides make sure that only a whole folder matches.
  if [[ ":$ORIGINAL_PATH:" == *":$HOME/.local/bin:"* ]]; then
    log debug "~/.local/bin is on PATH"
    return 0
  fi
  case "${SHELL##*/}" in
    zsh) startup_file="~/.zshenv" ;;
    bash) startup_file="~/.bashrc" ;;
    *) startup_file="your shell's startup file" ;;
  esac
  log warn "~/.local/bin isn't on PATH, so the 'dotyard' command won't be found. Add this line to $startup_file, then open a new terminal:"
  # The user's shell has to fill in $HOME and $PATH, not dotyard.
  print_always "  export PATH=\"\$HOME/.local/bin:\$PATH\""
}

# For doctor: checks the link of the command and makes it when it is missing.
# Also sets up git signing and checks PATH.
check_dotyard_command() {
  local state
  if ! dotfiles_repo_is_there; then
    return 0
  fi
  # A package has its own command, so no link and no PATH hint. The link would
  # also break: Homebrew's folder has the version in it, and goes with an update.
  if [[ $(print_installation_kind) == package ]]; then
    report_passed_check "dotyard command: from a package, $(shorten_home_path "$DOTYARD_FOLDER")/dotyard"
    check_git_signing
    return 0
  fi
  state="$(print_link_state "$DOTYARD_FOLDER/dotyard" "$DOTYARD_COMMAND_LINK")"
  log debug "self link ~/.local/bin/dotyard is $state"
  if [[ $state == linked ]]; then
    report_passed_check "self link: ~/.local/bin/dotyard"
  elif create_symlink dotyard "$DOTYARD_FOLDER/dotyard" ".local/bin/dotyard"; then
    report_passed_check "self link: made (or would make, in a dry run)"
  else
    report_failed_check "self link: not in place (see above)"
  fi
  check_git_signing
  check_command_folder_on_path
}

# For doctor: sets up git signing and says how this machine signs. Only for a
# repo whose gitconfig includes local.gitconfig, the file that this writes.
check_git_signing() {
  if ! grep -qs "local\.gitconfig" "$DOTYARD_REPO/config/git/gitconfig" "$DOTYARD_REPO/config/git/config"; then
    log debug "git signing: the gitconfig in the repo doesn't include local.gitconfig; nothing to set up"
    return 0
  fi
  if set_up_git_signing; then
    report_passed_check "git signing: $GIT_SIGNING_METHOD"
  fi
}
