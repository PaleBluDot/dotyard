# The self-update command: updates dotyard itself.
#
# The install script from the README downloads dotyard's repo. That is updated with git.
# A release is replaced by a newer one from GitHub. For any other dotyard, self-update
# says which command to use.

# Updates a dotyard that is its own repo, to the newest commit of the branch it is on. It
# stops when that would lose a change that the user made in it. With --check and in a dry
# run, it only says whether there is something new.
# Stops the run with exit code 1 when that failed.
update_dotyard_repo() {
  local new_commits shown_folder installed_commit last_downloaded_commit
  shown_folder="$(shorten_home_path "$DOTYARD_FOLDER")"
  if [[ -n $WANTED_VERSION ]]; then
    log error "self-update: this dotyard is updated from its repo, which only has the newest version; leave out --version"
    exit 2
  fi
  if ! safe_git -C "$DOTYARD_FOLDER" fetch --quiet --tags origin; then
    log error "couldn't get the newest dotyard from GitHub"
    exit 1
  fi
  if ! new_commits="$(safe_git -C "$DOTYARD_FOLDER" rev-list --count 'HEAD..@{upstream}' 2>/dev/null)"; then
    log error "$shown_folder isn't on a branch of dotyard's repo, so it can't be updated; run the install command from the README again"
    exit 1
  fi
  # --fork-point finds the last commit that came from GitHub, also when the branch started
  # again since. When that isn't the installed one, the user made commits of their own.
  installed_commit="$(safe_git -C "$DOTYARD_FOLDER" rev-parse HEAD)" || exit 1
  last_downloaded_commit="$(safe_git -C "$DOTYARD_FOLDER" merge-base --fork-point '@{upstream}' HEAD)" || last_downloaded_commit=""
  if [[ $new_commits == 0 ]]; then
    log success "dotyard is the latest version"
  elif [[ $CHECK_ONLY == true || $DRY_RUN == true ]]; then
    print_result "there is a newer dotyard (new changes: $new_commits). Update with: dotyard self-update"
  # reset and not merge, because the branch dev starts again after a release. --keep stops
  # when that would lose a changed file.
  elif [[ $last_downloaded_commit == "$installed_commit" ]] &&
    safe_git -C "$DOTYARD_FOLDER" reset --quiet --keep '@{upstream}'; then
    log success "dotyard is updated (new changes: $new_commits)"
  else
    log error "$shown_folder has changes of its own, so dotyard wasn't updated"
    exit 1
  fi
}

# Prints whether there is a newer dotyard, and how to get it. Changes nothing.
#   $1: the version that is installed
report_available_version() {
  local installed_version="$1"
  set_latest_version || exit 1
  if is_newer_version "$LATEST_VERSION" "$installed_version"; then
    print_result "dotyard $LATEST_VERSION is out (this is $installed_version). Update with: $(print_update_command)"
  else
    print_result "dotyard $installed_version is the latest version"
  fi
}

# Stops the run with exit code 1 when self-update can't update this dotyard, and
# says what to do instead.
require_updatable_installation() {
  local reason
  case "$(print_installation_kind)" in
    release) return 0 ;;
    clone) reason="this dotyard runs from a clone of its repo" ;;
    package) reason="this dotyard came from a package manager" ;;
    single-file) reason="this dotyard is a file on its own, $(shorten_home_path "$DOTYARD_FOLDER")/dotyard" ;;
  esac
  log warn "self-update: $reason, so nothing was changed. Update it with: $(print_update_command)"
  exit 1
}

# The version that self-update has to install. Empty when it is already there.
VERSION_TO_INSTALL=""

# Sets VERSION_TO_INSTALL: the one from --version, or else the latest release.
# Says so when there is nothing to install. Stops the run with exit code 1 when
# the latest release can't be found.
#   $1: the version that is installed
set_version_to_install() {
  local installed_version="$1"
  VERSION_TO_INSTALL=""
  if [[ -n $WANTED_VERSION ]]; then
    if [[ $WANTED_VERSION == "$installed_version" ]]; then
      log success "dotyard $installed_version is already installed"
    else
      VERSION_TO_INSTALL="$WANTED_VERSION"
    fi
    return 0
  fi
  set_latest_version || exit 1
  # Never go back to an older version, unless --version asks for it.
  if is_newer_version "$LATEST_VERSION" "$installed_version"; then
    VERSION_TO_INSTALL="$LATEST_VERSION"
  else
    log success "dotyard $installed_version is the latest version"
  fi
}

# Runs dotyard self-update. --check sets CHECK_ONLY, and --version sets
# WANTED_VERSION; see command-line.sh.
#   $@: has to be empty
cmd_self_update() {
  local installed_version
  if [[ $# -gt 0 ]]; then
    log error "self-update takes no tools (got: $*); to pick a version: --version X.Y.Z"
    exit 2
  fi
  if [[ $CHECK_ONLY == true && -n $WANTED_VERSION ]]; then
    log error "self-update: use --check or --version, not both"
    exit 2
  fi
  if [[ $(print_installation_kind) == repo ]]; then
    update_dotyard_repo
    return 0
  fi
  installed_version="$(print_dotyard_version)"
  if [[ $CHECK_ONLY == true ]]; then
    report_available_version "$installed_version"
    return 0
  fi

  require_updatable_installation
  set_version_to_install "$installed_version"
  if [[ -z $VERSION_TO_INSTALL ]]; then
    return 0
  fi
  # Before the dry run, so that it doesn't promise what the real run refuses.
  check_install_folder || exit 1
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would replace dotyard $installed_version with $VERSION_TO_INSTALL"
    return 0
  fi
  install_release "$VERSION_TO_INSTALL" || exit 1
  log success "dotyard: $installed_version → $VERSION_TO_INSTALL"
}
