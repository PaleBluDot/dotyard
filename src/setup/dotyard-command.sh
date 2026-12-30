# Looks after the dotyard command, ~/.local/bin/dotyard.
#
# This says where the link is, and how to put its folder on PATH. install-release.sh makes
# the link the first time. doctor-own-files.sh checks it, and repairs it in doctor fix.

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
