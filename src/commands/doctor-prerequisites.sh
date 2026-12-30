# Doctor's checks for the system and git.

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

# Checks that git is there.
check_git() {
  if command -v git >/dev/null 2>&1; then
    report_passed_check "git: $(safe_git --version) at $(command -v git)"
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
