# Installs dotyard itself, and checks that its command works.
#
# install_dotyard is for "curl ... | bash": it clones dotyard's repo and links
# the command. The rest is for doctor.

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

# Stops the install when git is missing and can't be installed.
require_git_for_install() {
  if command -v git >/dev/null 2>&1; then
    return 0
  fi
  install_prerequisite git || true
  if [[ $DRY_RUN != true ]] && ! command -v git >/dev/null 2>&1; then
    log error "install: git is needed and couldn't be installed"
    exit 1
  fi
}

# Stops the install when there is another dotyard command. With --force, a link
# is replaced, but never a real file.
#   $1: the folder dotyard is installed in
refuse_to_replace_other_dotyard() {
  if [[ ! -e $DOTYARD_COMMAND_LINK && ! -L $DOTYARD_COMMAND_LINK ]]; then
    return 0
  fi
  if [[ $(readlink "$DOTYARD_COMMAND_LINK" 2>/dev/null || true) == "$1/dotyard" ]]; then
    return 0
  fi
  if [[ ! -L $DOTYARD_COMMAND_LINK || $FORCE != true ]]; then
    log error "install: $(shorten_home_path "$DOTYARD_COMMAND_LINK") already exists and isn't this install; remove it first"
    exit 1
  fi
}

# Clones dotyard's repo, or updates the clone that is there. Stops the run when
# that fails.
#   $1: the folder for the clone
clone_or_update_dotyard() {
  local install_folder="$1" shown_folder
  shown_folder="$(shorten_home_path "$install_folder")"
  if [[ -d $install_folder/.git ]]; then
    log info "install: updating $shown_folder"
    if ! run_cmd git -C "$install_folder" pull --ff-only; then
      log error "install: updating $shown_folder failed"
      exit 1
    fi
  elif [[ -e $install_folder ]]; then
    log error "install: $shown_folder exists and isn't a git clone; move it first"
    exit 1
  else
    run_cmd mkdir -p "$(dirname "$install_folder")"
    if ! run_cmd git clone "$SELF_REPO_URL" "$install_folder"; then
      log error "install: cloning $SELF_REPO_URL failed"
      exit 1
    fi
  fi
}

# Installs dotyard, or updates an earlier install. Only that: the user runs
# dotyard after it.
install_dotyard() {
  local install_folder="${XDG_DATA_HOME:-$HOME/.local/share}/dotyard"
  require_git_for_install
  # Before anything is downloaded.
  refuse_to_replace_other_dotyard "$install_folder"
  clone_or_update_dotyard "$install_folder"
  run_cmd mkdir -p "$(dirname "$DOTYARD_COMMAND_LINK")"
  run_cmd ln -sfn "$install_folder/dotyard" "$DOTYARD_COMMAND_LINK"
  check_command_folder_on_path
  if [[ $DRY_RUN == true ]]; then
    log info "dry run: nothing was installed"
  else
    log success "dotyard is installed; run: dotyard doctor"
  fi
}

# For doctor: checks the link of the command and makes it when it is missing.
# Also sets up git signing and checks PATH.
check_dotyard_command() {
  local state
  if [[ -z $DOTYARD_REPO ]]; then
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
  if set_up_git_signing; then
    report_passed_check "git signing: $GIT_SIGNING_METHOD"
  fi
  check_command_folder_on_path
}
