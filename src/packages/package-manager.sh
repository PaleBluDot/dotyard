# Installs and removes packages with a package manager.
#
# run_package_manager does that, for one package or for several in one call. Which
# packages a tool has is decided in tool-package.sh and config/tool-manifest-fields.sh.

# true once this run has refreshed apt's package lists.
APT_UPDATED=false

# apt warns that its output may change when it isn't on a terminal. dotyard only
# shows the output and doesn't read it, so this turns the warning off.
readonly APT_WITHOUT_WARNING=(apt -o Apt::Cmd::Disable-Script-Warning=true)

# true once the user refused sudo for the packages of all tools. sudo isn't asked again
# then.
ROOT_WAS_REFUSED=false

# The command that installs or removes packages. Set by set_install_command
# and set_remove_command.
PACKAGE_COMMAND=()

# The program that installs packages from the AUR here: yay or paru. Empty when
# neither can be used. Set by set_aur_helper.
AUR_HELPER=""

# Says whether pacman's repos on this machine have a package or a group with
# this name. A manifest can name a package that is only in Omarchy's repo, and
# other Arch systems don't have that.
#   $1: the package
pacman_repos_have_package() {
  pacman -Si "$1" >/dev/null 2>&1 || pacman -Sg "$1" >/dev/null 2>&1
}

# Puts yay or paru in AUR_HELPER, the first one that can be used here.
set_aur_helper() {
  local program
  AUR_HELPER=""
  for program in yay paru; do
    if package_manager_works "$program"; then
      AUR_HELPER="$program"
      return 0
    fi
  done
}

# Sets PACKAGE_COMMAND to install a package with yay or paru.
#   $1: yay or paru
#   $2: the package
set_aur_install_command() {
  if [[ $1 == yay ]]; then
    PACKAGE_COMMAND=(yay -S --needed --noconfirm --answerdiff None --answerclean None "$2")
  else
    PACKAGE_COMMAND=(paru -S --needed --noconfirm --skipreview "$2")
  fi
}

# Sets PACKAGE_COMMAND to install a package.
#   $1: the package manager
#   $2: the package. pacman, apt, dnf and brew can get more of them after it.
# Exit code: 1 when that isn't possible here.
set_install_command() {
  local manager="$1" package="$2"
  shift
  case "$manager" in
    # Only from pacman's own repos, never from the AUR: tool-package.sh decides
    # whether a tool may come from there.
    pacman) PACKAGE_COMMAND=(pacman -S --needed --noconfirm "$@") ;;
    yay | paru) set_aur_install_command "$manager" "$package" ;;
    apt) PACKAGE_COMMAND=("${APT_WITHOUT_WARNING[@]}" install -y "$@") ;;
    dnf) PACKAGE_COMMAND=(dnf install -y "$@") ;;
    brew) PACKAGE_COMMAND=(brew install "$@") ;;
    winget) PACKAGE_COMMAND=(winget install -e --accept-package-agreements --accept-source-agreements --id "$package") ;;
    choco) PACKAGE_COMMAND=(choco install -y "$package") ;;
    scoop) PACKAGE_COMMAND=(scoop install "$package") ;;
    mise) PACKAGE_COMMAND=(mise use --global "$package") ;;
    cargo) PACKAGE_COMMAND=(cargo install "$package") ;;
    # In the home folder, so that it doesn't need root.
    npm) PACKAGE_COMMAND=(npm install --global --prefix "$HOME/.local" "$package") ;;
    *)
      log error "can't install $package: no package manager for ${DOTYARD_OS:-this OS}"
      return 1
      ;;
  esac
}

# Sets PACKAGE_COMMAND to remove a package.
#   $1: the package manager
#   $2: the package
# Exit code: 1 when that isn't possible here.
set_remove_command() {
  local manager="$1" package="$2"
  case "$manager" in
    # A package from the AUR is removed like any other.
    pacman | yay | paru) PACKAGE_COMMAND=(pacman -R --noconfirm "$package") ;;
    apt) PACKAGE_COMMAND=("${APT_WITHOUT_WARNING[@]}" remove -y "$package") ;;
    dnf) PACKAGE_COMMAND=(dnf remove -y "$package") ;;
    brew) PACKAGE_COMMAND=(brew uninstall "$package") ;;
    winget) PACKAGE_COMMAND=(winget uninstall -e --id "$package") ;;
    choco) PACKAGE_COMMAND=(choco uninstall -y "$package") ;;
    scoop) PACKAGE_COMMAND=(scoop uninstall "$package") ;;
    mise) PACKAGE_COMMAND=(mise unuse --global "$package") ;;
    cargo) PACKAGE_COMMAND=(cargo uninstall "$package") ;;
    npm) PACKAGE_COMMAND=(npm uninstall --global --prefix "$HOME/.local" "$package") ;;
    *)
      log error "can't remove $package: no package manager for ${DOTYARD_OS:-this OS}"
      return 1
      ;;
  esac
}

# Says whether installing or removing a package needs root. yay and paru run as the
# user, but ask for sudo themselves.
#   $1: the package manager
package_manager_uses_root() {
  list_has_word "pacman yay paru apt dnf" "$1"
}

# Checks that the program in PACKAGE_COMMAND is there and may run, and puts sudo
# in front when it needs root.
#   $1: install or remove, for messages
#   $2: the package or packages, for messages
# Exit code: 1 when it can't run.
prepare_package_command() {
  local action="$1" package="$2" program="${PACKAGE_COMMAND[0]}"
  case "$program" in
    # These need root.
    pacman | apt | dnf)
      if [[ $EUID -ne 0 ]]; then
        if ! command -v sudo >/dev/null 2>&1; then
          log error "can't $action $package: needs root, and sudo isn't installed"
          return 1
        fi
        if [[ $ROOT_WAS_REFUSED == true ]]; then
          log error "can't $action $package: needs root, and sudo was refused"
          return 1
        fi
        PACKAGE_COMMAND=(sudo "${PACKAGE_COMMAND[@]}")
      fi
      ;;
    # These have to run as the user. yay and paru ask for sudo themselves.
    *)
      if ! command -v "$program" >/dev/null 2>&1; then
        log error "can't $action $package: $program isn't installed"
        return 1
      fi
      if ! package_manager_works "$program"; then
        log error "can't $action $package: $program doesn't run as root"
        return 1
      fi
      ;;
  esac
}

# Refreshes apt's package lists, once per run. A new machine has none, and then
# apt finds no packages.
refresh_apt_package_lists() {
  if [[ $APT_UPDATED == true ]]; then
    return 0
  fi
  APT_UPDATED=true
  run_cmd_as_root "${APT_WITHOUT_WARNING[@]}" update
}

# Installs or removes a package. The package manager's own output goes to the
# log, and the terminal shows it only with --verbose.
#   $1: install or remove
#   $2: the package manager
#   $3 and on: the package. More than one only to install with pacman, apt, dnf or brew.
# Exit code: not 0 when it failed.
run_package_manager() {
  local action="$1" manager="$2" exit_code=0
  shift 2
  if [[ $action == install ]]; then
    set_install_command "$manager" "$@" || return 1
  else
    set_remove_command "$manager" "$1" || return 1
  fi
  prepare_package_command "$action" "$*" || return 1

  HIDE_COMMAND_OUTPUT=true
  if [[ $action == install && $manager == apt ]]; then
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
