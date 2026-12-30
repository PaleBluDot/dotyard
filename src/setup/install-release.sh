# Installs a release of dotyard into INSTALL_FOLDER, ~/.local/share/dotyard.
#
# install_dotyard is the first install, from curl | bash. install_release puts
# one version in place, and dotyard self-update uses it too. A new version is
# downloaded and checked in a folder of its own first, so a download that fails
# never breaks the dotyard that is there.

# Says whether a clone has work that isn't on GitHub: changed or new files,
# stashes, or commits that no remote branch has. Also yes when git can't tell.
#   $1: the folder of the clone
clone_has_local_work() {
  local clone_folder="$1" changed_files stashes unpushed_commits
  changed_files="$(git -C "$clone_folder" status --porcelain 2>/dev/null)" || return 0
  stashes="$(git -C "$clone_folder" stash list 2>/dev/null)" || return 0
  unpushed_commits="$(git -C "$clone_folder" log --oneline HEAD --branches --not --remotes 2>/dev/null)" || return 0
  [[ -n $changed_files$stashes$unpushed_commits ]]
}

# Checks that INSTALL_FOLDER is free, or holds something that may be replaced: a
# release, or a clone without local work, which the old installer made.
# Exit code: 1, after an error message, when it has to stay.
check_install_folder() {
  local shown_folder
  shown_folder="$(shorten_home_path "$INSTALL_FOLDER")"
  if [[ -L $INSTALL_FOLDER ]]; then
    log error "$shown_folder is a link; remove it first"
    return 1
  fi
  if [[ ! -e $INSTALL_FOLDER ]]; then
    return 0
  fi
  if [[ -e $INSTALL_FOLDER/.git ]]; then
    if clone_has_local_work "$INSTALL_FOLDER"; then
      log error "$shown_folder is a git clone with changes that aren't on GitHub (or git can't tell); push them or move the folder first"
      return 1
    fi
    log debug "$shown_folder is a clone without changes, so it can be replaced"
    return 0
  fi
  # Every released dotyard has a line with its version.
  if ! grep -q '^DOTYARD_VERSION=' "$INSTALL_FOLDER/dotyard" 2>/dev/null; then
    log error "$shown_folder exists and isn't a dotyard install; move it first"
    return 1
  fi
}

# Checks that the dotyard command, ~/.local/bin/dotyard, is free or already
# belongs to this install. --force also replaces a link to another dotyard, but
# never a real file.
# Exit code: 1, after an error message, when it has to stay.
check_command_link() {
  if [[ ! -e $DOTYARD_COMMAND_LINK && ! -L $DOTYARD_COMMAND_LINK ]]; then
    return 0
  fi
  if [[ $(readlink "$DOTYARD_COMMAND_LINK" 2>/dev/null || true) == "$INSTALL_FOLDER/dotyard" ]]; then
    return 0
  fi
  if [[ -L $DOTYARD_COMMAND_LINK && $FORCE == true ]]; then
    return 0
  fi
  log error "$(shorten_home_path "$DOTYARD_COMMAND_LINK") already exists and isn't this install; remove it first"
  return 1
}

# Puts a new folder in the place of INSTALL_FOLDER. The old one is only deleted
# once the new one is there, and goes back when that fails.
#   $1: the new folder
#   $2: a path that is free, for the old folder in the meantime
# Exit code: 1, after an error message, when that failed.
swap_install_folder() {
  local new_folder="$1" previous_folder="$2"
  if [[ -e $INSTALL_FOLDER ]] && ! mv "$INSTALL_FOLDER" "$previous_folder"; then
    log error "couldn't move the old dotyard out of $INSTALL_FOLDER; it is still there"
    return 1
  fi
  if ! mv "$new_folder" "$INSTALL_FOLDER"; then
    log error "couldn't move the new dotyard to $INSTALL_FOLDER"
    if [[ -e $previous_folder ]] && ! mv "$previous_folder" "$INSTALL_FOLDER"; then
      log error "the old dotyard is in $previous_folder now; move it back by hand"
    fi
    return 1
  fi
  # The new version works by now, so this is no reason to call it a failure.
  if ! rm -rf "$previous_folder"; then
    log warn "couldn't delete the old dotyard in $previous_folder; delete it by hand"
  fi
}

# Downloads a release and puts it in INSTALL_FOLDER. Call check_install_folder
# first, because this replaces what is there. Not for a dry run.
#   $1: the version
# Exit code: 1, after an error message, when that failed. What was installed
# before is then still there.
install_release() {
  local version="$1" download_folder exit_code=0
  log info "downloading dotyard $version"
  # Next to INSTALL_FOLDER, so on the same disk: moving a folder is then one
  # step, and not a copy that can stop halfway.
  mkdir -p "$(dirname "$INSTALL_FOLDER")" || return 1
  download_folder="$(mktemp -d "$INSTALL_FOLDER.download.XXXXXX")" || return 1
  if ! download_and_unpack_release "$version" "$download_folder" ||
    ! swap_install_folder "$download_folder/dotyard-$version" "$download_folder.previous"; then
    exit_code=1
  fi
  rm -rf "$download_folder"
  return "$exit_code"
}

# From curl | bash: installs the latest release and links the dotyard command to
# it. Nothing else is set up: the user runs dotyard next. Stops the run with
# exit code 1 when something is wrong.
install_dotyard() {
  local program
  for program in curl tar; do
    if ! command -v "$program" >/dev/null 2>&1; then
      log error "installing dotyard needs $program; install that first"
      exit 1
    fi
  done
  # Everything that can stop the install is checked before the download.
  check_command_link || exit 1
  check_install_folder || exit 1
  set_latest_version || exit 1

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would install dotyard $LATEST_VERSION to $(shorten_home_path "$INSTALL_FOLDER") and link $(shorten_home_path "$DOTYARD_COMMAND_LINK") to it"
    return 0
  fi
  install_release "$LATEST_VERSION" || exit 1
  run_cmd mkdir -p "$(dirname "$DOTYARD_COMMAND_LINK")"
  run_cmd ln -sfn "$INSTALL_FOLDER/dotyard" "$DOTYARD_COMMAND_LINK"
  check_command_folder_on_path
  log success "dotyard $LATEST_VERSION is installed; run: dotyard doctor"
}
