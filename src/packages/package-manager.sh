# Installs and removes packages with this machine's package manager.
#
# install_packages and remove_packages run pacman (or yay for the AUR), apt, dnf, brew or
# winget, whichever detect_platform found.

APT_UPDATED="${APT_UPDATED:-false}"

# True when pacman can install <name> from this machine's repos: a package
# or a group. A package that isn't is tried in the AUR (_pm,
# print_available_version), so manifest.yml can name packages that are
# in Omarchy's repo on Omarchy and in the AUR on plain Arch.
pacman_repos_have_package() {
  pacman -Si "$1" >/dev/null 2>&1 || pacman -Sg "$1" >/dev/null 2>&1
}

# Install or remove one package with this OS's package manager.
# _pm install|remove <package>
_pm() {
  local action="$1" package="$2"
  local -a cmd

  case "$action:$PKG_MANAGER" in
    # aur/<name> (manifest.yml): an AUR package, installed with yay. yay
    # runs as you and asks for sudo itself; pacman removes it like any other.
    install:pacman)
      if [[ $package != aur/* ]] && ! pacman_repos_have_package "$package"; then
        # Not in this machine's repos (plain Arch has no [omarchy] repo, for
        # one): the AUR, with yay, when it's there.
        if command -v yay >/dev/null 2>&1 && yay -Si "$package" >/dev/null 2>&1; then
          log info "$package isn't in the pacman repos here; installing it from the AUR with yay"
          package="aur/$package"
        elif ! command -v yay >/dev/null 2>&1; then
          log error "can't $action $package: it isn't in the pacman repos here, and yay (for the AUR) isn't installed"
          return 1
        fi
      fi
      if [[ $package == aur/* ]]; then
        cmd=(yay -S --needed --noconfirm --answerdiff None --answerclean None "${package#aur/}")
      else
        cmd=(pacman -S --needed --noconfirm "$package")
      fi
      ;;
    remove:pacman)  cmd=(pacman -R --noconfirm "${package#aur/}") ;;
    # apt (not apt-get), as used by hand on Debian/Ubuntu. The -o option turns
    # off apt's "no stable CLI interface" warning, printed when its output is
    # piped (run_cmd pipes it into the log).
    install:apt)    cmd=(apt -o Apt::Cmd::Disable-Script-Warning=true install -y "$package") ;;
    remove:apt)     cmd=(apt -o Apt::Cmd::Disable-Script-Warning=true remove -y "$package") ;;
    install:dnf)    cmd=(dnf install -y "$package") ;;
    remove:dnf)     cmd=(dnf remove -y "$package") ;;
    install:brew)   cmd=(brew install "$package") ;;
    remove:brew)    cmd=(brew uninstall "$package") ;;
    install:winget)
      cmd=(winget install -e --accept-package-agreements --accept-source-agreements --id "$package")
      ;;
    remove:winget)  cmd=(winget uninstall -e --id "$package") ;;
    *)
      log error "can't $action $package: no package manager for ${DOTYARD_OS:-this OS}"
      return 1
      ;;
  esac

  if [[ $PKG_MANAGER == brew ]] && ! command -v brew >/dev/null 2>&1; then
    log error "can't $action $package: Homebrew isn't installed (https://brew.sh)"
    return 1
  fi

  if [[ ${cmd[0]} == yay ]]; then
    if ! command -v yay >/dev/null 2>&1; then
      log error "can't $action $package: it's an AUR package and yay isn't installed"
      return 1
    fi
    if [[ $EUID -eq 0 ]]; then
      log error "can't $action $package: yay doesn't run as root"
      return 1
    fi
  # Linux package managers need root. $EUID is 0 when already root (VMs, containers).
  elif [[ $DOTYARD_OS == linux && $EUID -ne 0 ]]; then
    if ! command -v sudo >/dev/null 2>&1; then
      log error "can't $action $package: needs root, and sudo isn't installed"
      return 1
    fi
    cmd=(sudo "${cmd[@]}")
  fi
  # The package manager's own output (downloads, brew's warnings) goes to
  # the log; the terminal shows it only with -v. The [INFO] lines stay.
  HIDE_COMMAND_OUTPUT=true
  # apt needs fresh package lists on a new machine; once per run is enough.
  if [[ $action == install && $PKG_MANAGER == apt && $APT_UPDATED != true ]]; then
    APT_UPDATED=true
    if [[ ${cmd[0]} == sudo ]]; then
      run_cmd sudo apt -o Apt::Cmd::Disable-Script-Warning=true update
    else
      run_cmd apt -o Apt::Cmd::Disable-Script-Warning=true update
    fi
  fi

  local code=0
  run_cmd "${cmd[@]}" || code=$?
  HIDE_COMMAND_OUTPUT=false
  # The installed packages changed: read the list again.
  if [[ $PACMAN_PACKAGES_LOADED == true && $DRY_RUN != true ]]; then
    load_pacman_packages
  fi
  return "$code"
}

# Several names: each one that's missing is installed (each installed one
# removed), one package manager call per name.
install_packages() {
  local name
  for name in $1; do
    if [[ $1 == *" "* ]] && print_one_package_version "$name" >/dev/null; then
      log debug "package $name: already installed"
      continue
    fi
    _pm install "$name" || return 1
  done
}
remove_packages() {
  local name
  for name in $1; do
    if [[ $1 == *" "* ]] && ! print_one_package_version "$name" >/dev/null; then
      continue
    fi
    _pm remove "$name" || return 1
  done
}
