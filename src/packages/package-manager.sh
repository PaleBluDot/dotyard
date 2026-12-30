# Installs and removes packages with this machine's package manager.
#
# install_packages and remove_packages run pacman (or yay for the AUR), apt,
# dnf, brew or winget, whichever detect_platform found.

# true once this run has refreshed apt's package lists.
APT_UPDATED="${APT_UPDATED:-false}"

# apt warns that its output may change when it isn't on a terminal. dotyard only
# shows the output and doesn't read it, so this turns the warning off.
readonly APT_WITHOUT_WARNING=(apt -o Apt::Cmd::Disable-Script-Warning=true)

# The command that installs or removes one package. Set by set_install_command
# and set_remove_command.
PACKAGE_COMMAND=()

# Says whether pacman's repos on this machine have a package or a group with
# this name. manifest.yml can name a package that is in Omarchy's repo, and
# only in the AUR on other Arch systems.
#   $1: the package
pacman_repos_have_package() {
  pacman -Si "$1" >/dev/null 2>&1 || pacman -Sg "$1" >/dev/null 2>&1
}

# Checks that yay is there and may run.
#   $1: the package, for messages
# Exit code: 1 when yay can't run.
check_yay_can_run() {
  if ! command -v yay >/dev/null 2>&1; then
    log error "can't install $1: it's an AUR package and yay isn't installed"
    return 1
  fi
  if [[ $EUID -eq 0 ]]; then
    log error "can't install $1: yay doesn't run as root"
    return 1
  fi
}

# Sets PACKAGE_COMMAND to install a package on Arch: with pacman, or with yay
# when the package is only in the AUR.
#   $1: the package. aur/<name> always comes from the AUR.
# Exit code: 1 when it needs yay and yay can't run.
set_arch_install_command() {
  local package="$1"
  if [[ $package != aur/* ]] && ! pacman_repos_have_package "$package"; then
    if ! command -v yay >/dev/null 2>&1; then
      log error "can't install $package: it isn't in the pacman repos here, and yay (for the AUR) isn't installed"
      return 1
    fi
    if yay -Si "$package" >/dev/null 2>&1; then
      log info "$package isn't in the pacman repos here; installing it from the AUR with yay"
      package="aur/$package"
    fi
    # In neither: let pacman say that it doesn't exist.
  fi
  if [[ $package == aur/* ]]; then
    check_yay_can_run "$package" || return 1
    PACKAGE_COMMAND=(yay -S --needed --noconfirm --answerdiff None --answerclean None "${package#aur/}")
  else
    PACKAGE_COMMAND=(pacman -S --needed --noconfirm "$package")
  fi
}

# Sets PACKAGE_COMMAND to install a package.
#   $1: the package
# Exit code: 1 when that isn't possible here.
set_install_command() {
  case "$PKG_MANAGER" in
    pacman) set_arch_install_command "$1" ;;
    apt) PACKAGE_COMMAND=("${APT_WITHOUT_WARNING[@]}" install -y "$1") ;;
    dnf) PACKAGE_COMMAND=(dnf install -y "$1") ;;
    brew) PACKAGE_COMMAND=(brew install "$1") ;;
    winget) PACKAGE_COMMAND=(winget install -e --accept-package-agreements --accept-source-agreements --id "$1") ;;
    *)
      log error "can't install $1: no package manager for ${DOTYARD_OS:-this OS}"
      return 1
      ;;
  esac
}

# Sets PACKAGE_COMMAND to remove a package.
#   $1: the package
# Exit code: 1 when that isn't possible here.
set_remove_command() {
  case "$PKG_MANAGER" in
    # A package from the AUR is removed like any other.
    pacman) PACKAGE_COMMAND=(pacman -R --noconfirm "${1#aur/}") ;;
    apt) PACKAGE_COMMAND=("${APT_WITHOUT_WARNING[@]}" remove -y "$1") ;;
    dnf) PACKAGE_COMMAND=(dnf remove -y "$1") ;;
    brew) PACKAGE_COMMAND=(brew uninstall "$1") ;;
    winget) PACKAGE_COMMAND=(winget uninstall -e --id "$1") ;;
    *)
      log error "can't remove $1: no package manager for ${DOTYARD_OS:-this OS}"
      return 1
      ;;
  esac
}

# Checks that the program in PACKAGE_COMMAND is there and may run, and puts sudo
# in front when it needs root.
#   $1: install or remove, for messages
#   $2: the package, for messages
# Exit code: 1 when it can't run.
prepare_package_command() {
  local action="$1" package="$2" program="${PACKAGE_COMMAND[0]}"
  if [[ $program == brew ]] && ! command -v brew >/dev/null 2>&1; then
    log error "can't $action $package: Homebrew isn't installed (https://brew.sh)"
    return 1
  fi

  # yay has to run as the user. It asks for sudo itself.
  if [[ $program == yay ]]; then
    return 0
  fi

  # The other package managers on Linux need root.
  if [[ $DOTYARD_OS == linux && $EUID -ne 0 ]]; then
    if ! command -v sudo >/dev/null 2>&1; then
      log error "can't $action $package: needs root, and sudo isn't installed"
      return 1
    fi
    PACKAGE_COMMAND=(sudo "${PACKAGE_COMMAND[@]}")
  fi
}

# Refreshes apt's package lists, once per run. A new machine has none, and then
# apt finds no packages.
refresh_apt_package_lists() {
  if [[ $PKG_MANAGER != apt || $APT_UPDATED == true ]]; then
    return 0
  fi
  APT_UPDATED=true
  run_cmd_as_root "${APT_WITHOUT_WARNING[@]}" update
}

# Installs or removes one package. The package manager's own output goes to the
# log, and the terminal shows it only with --verbose.
#   $1: install or remove
#   $2: the package
# Exit code: not 0 when it failed.
run_package_manager() {
  local action="$1" package="$2" exit_code=0
  if [[ $action == install ]]; then
    set_install_command "$package" || return 1
  else
    set_remove_command "$package" || return 1
  fi
  prepare_package_command "$action" "$package" || return 1

  HIDE_COMMAND_OUTPUT=true
  if [[ $action == install ]]; then
    refresh_apt_package_lists
  fi
  run_cmd "${PACKAGE_COMMAND[@]}" || exit_code=$?
  HIDE_COMMAND_OUTPUT=false

  # The list of installed packages isn't right any more.
  if [[ $PACMAN_PACKAGES_LOADED == true && $DRY_RUN != true ]]; then
    load_pacman_packages
  fi
  return "$exit_code"
}

# Installs a tool's package. With several packages, only the missing ones.
#   $1: the package, or several with spaces between
# Exit code: 1 at the first one that failed.
install_packages() {
  local package
  for package in $1; do
    if [[ $1 == *" "* ]] && print_one_package_version "$package" >/dev/null; then
      log debug "package $package: already installed"
      continue
    fi
    run_package_manager install "$package" || return 1
  done
}

# Removes a tool's package. With several packages, only the installed ones.
#   $1: the package, or several with spaces between
# Exit code: 1 at the first one that failed.
remove_packages() {
  local package
  for package in $1; do
    if [[ $1 == *" "* ]] && ! print_one_package_version "$package" >/dev/null; then
      continue
    fi
    run_package_manager remove "$package" || return 1
  done
}
