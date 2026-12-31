# Doctor's checks for the system and git, and for what a repair needs: root rights and a
# network. A repair that can't work is left for the user, with the step to take.

# Why this user can't do something as root now, and what to do. Empty when it may work.
# Set by set_root_problem.
ROOT_PROBLEM=""

# Why a package can't be installed now, and what to do. Empty when it may work. Set by
# set_install_problem.
INSTALL_PROBLEM=""

# Sets ROOT_PROBLEM. On a terminal, only the password shows whether the user may use sudo,
# so that isn't known here.
set_root_problem() {
  ROOT_PROBLEM=""
  if [[ $EUID -eq 0 ]]; then
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    ROOT_PROBLEM="it needs root, and sudo isn't installed; install sudo as root"
  # Only for the repair itself: doctor and a dry run never call sudo.
  elif [[ $DOCTOR_FIXES_PROBLEMS == true && $DRY_RUN != true ]] && ! has_terminal &&
    ! sudo -n true </dev/null >/dev/null 2>&1; then
    ROOT_PROBLEM="it needs root, and without a terminal sudo can't ask for your password; open a terminal"
  fi
}

# Says whether this computer surely has no network: Linux has no route to anywhere but
# itself. It asks the network nothing, so a network that doesn't work isn't noticed.
network_is_off() {
  [[ $DOTYARD_OS == linux && -r /proc/net/route ]] || return 1
  # The first line has the names of the columns. The file for IPv6 has none, and has the
  # network device at the end of the line. lo is the computer itself.
  [[ -z $(tail -n +2 /proc/net/route) ]] && ! grep -qsv ' lo$' /proc/net/ipv6_route
}

# Sets INSTALL_PROBLEM.
#   $1: the package manager
set_install_problem() {
  INSTALL_PROBLEM=""
  if package_manager_uses_root "$1"; then
    set_root_problem
    INSTALL_PROBLEM="$ROOT_PROBLEM"
  fi
  if [[ -z $INSTALL_PROBLEM ]] && network_is_off; then
    INSTALL_PROBLEM="this computer has no network; connect it"
  fi
}

# Checks that dotyard supports this system.
check_operating_system() {
  if [[ -z $DOTYARD_OS ]]; then
    report_failed_check "OS: not supported ($(uname -s))"
  elif [[ $DOTYARD_OS != linux ]]; then
    report_passed_check "OS: $DOTYARD_OS"
  elif [[ -n $DISTRO_FAMILY ]]; then
    report_passed_check "OS: linux, $DOTYARD_DISTRO (package manager: $PKG_MANAGER)"
  else
    report_failed_check "OS: linux, but this distro isn't supported ($DOTYARD_DISTRO)"
  fi
}

# Checks that git is there and works. On a Mac, Apple's own command installs it: Homebrew
# needs those tools too.
check_git() {
  local git_version
  set_install_problem "$PKG_MANAGER"
  if git_works; then
    # This reads the user's config. With a mistake in it, git itself shows the file and line.
    if git_version="$(safe_git --version)"; then
      report_passed_check "git: $git_version at $(command -v git)"
    else
      report_failed_check "git: it can't read its settings; to see where the mistake is, run: git --version"
    fi
  elif [[ $DOTYARD_OS == macos ]]; then
    report_failed_check "git: not installed; run: xcode-select --install"
  elif [[ -n $PKG_MANAGER && -n $INSTALL_PROBLEM ]]; then
    report_failed_check "git: not installed, and $INSTALL_PROBLEM, then run: dotyard doctor fix"
  elif [[ -n $PKG_MANAGER ]]; then
    report_repairable_problem "git: not installed" "install git with $PKG_MANAGER" repair_missing_git
  else
    report_failed_check "git: not installed; install it yourself, because dotyard knows no package manager here"
  fi
}

# Installs git.
# Exit code: 1 when it failed.
repair_missing_git() {
  install_git
}

# Checks git for one tool. Only a tool with clones needs it.
check_git_for_clones() {
  if [[ $MANIFEST_IS_VALID == true && -n $(list_tool_clones "$DOCTOR_TOOL") ]]; then
    check_git
  fi
}
