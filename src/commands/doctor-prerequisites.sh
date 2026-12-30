# Doctor's checks for the system, git and yq.
#
# git and yq are installed when they are missing.

# true once check_yq has found the right yq.
YQ_OK=false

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

# Installs a program that dotyard needs when it is missing.
#   $1: git or yq
# Exit code: 1 when it is still missing after that.
ensure_program_is_installed() {
  if command -v "$1" >/dev/null 2>&1; then
    return 0
  fi
  install_prerequisite "$1" || true
  command -v "$1" >/dev/null 2>&1
}

# Prints why a program is still missing after ensure_program_is_installed.
explain_missing_program() {
  if [[ $DRY_RUN == true ]]; then
    echo "not installed (dry run: nothing was installed)"
  else
    echo "not installed"
  fi
}

# Checks that git is there.
check_git() {
  if ensure_program_is_installed git; then
    report_passed_check "git: $(git --version) at $(command -v git)"
  else
    report_failed_check "git: $(explain_missing_program)"
  fi
}

# Checks that yq is there, and that it is the right one. There are two programs
# with this name. dotyard needs the one by mikefarah, version 4. The other one,
# written in Python, reads other expressions.
check_yq() {
  local version
  if ! ensure_program_is_installed yq; then
    report_failed_check "yq: $(explain_missing_program) (needs mikefarah/yq v4)"
    return 0
  fi
  version="$(yq --version 2>&1 || true)"
  log debug "yq --version: $version"
  if [[ $version == *mikefarah* ]]; then
    YQ_OK=true
    report_passed_check "yq: $version at $(command -v yq)"
  else
    # Not replaced: the user may need the other one for something else.
    report_failed_check "yq: $(command -v yq) is not mikefarah/yq ($version); remove it, then run doctor again"
  fi
}
