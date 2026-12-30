# The self-update command: updates dotyard itself, from its GitHub releases.
#
# It only replaces a dotyard that the curl line from the README installed.
# Otherwise it says which command to use.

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
