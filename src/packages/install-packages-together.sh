# Installs the packages of several tools with one call of the package manager.
#
# Starting the package manager once for each tool is slow. So link and the setup screen
# call install_packages_of_next_tools before they set up a tool. The tools after that
# find their package installed, and only have to be linked.
#
# This never decides that a tool failed. Whatever it leaves out, or can't install, is
# handled by install_tool_package when it is the tool's turn, with a message about
# that tool.

# The package managers that take several packages in one call, and are quicker that
# way. The others install one by one: yay and paru build each package, cargo compiles
# it, and winget only takes one package with --id.
readonly PACKAGE_MANAGERS_FOR_SEVERAL="pacman apt dnf brew"

# The tools that install_packages_of_next_tools has looked at in this run, with a
# space before each.
TOOLS_CHECKED_FOR_PACKAGES=""

# The packages for the next call, and the tools they belong to, with commas between.
PACKAGES_TO_INSTALL=()
TOOLS_TO_INSTALL=""

# true when the sudo password was asked before the first tool. The setup screen sets
# it.
ROOT_PASSWORD_WAS_ASKED=false

# Installs the missing packages of a tool and of the tools after it, in one call. It
# stops at the first tool with a hook that runs right after that tool: the hook can
# prepare something for the tools after it, such as another place to get packages
# from. When it is the turn of the first tool after the hook, this goes on from there.
# Does nothing for a tool it has looked at already, and leaves a single package to
# install_tool_package.
#   $@: the tool whose turn it is, and the ones after it, in the order of the run
install_packages_of_next_tools() {
  local tool
  if list_has_word "$TOOLS_CHECKED_FOR_PACKAGES" "$1" ||
    ! list_has_word "$PACKAGE_MANAGERS_FOR_SEVERAL" "$PKG_MANAGER"; then
    return 0
  fi
  PACKAGES_TO_INSTALL=()
  TOOLS_TO_INSTALL=""
  PACKAGES_BEING_INSTALLED=""
  for tool in "$@"; do
    TOOLS_CHECKED_FOR_PACKAGES+=" $tool"
    if ! tool_is_used_here "$tool"; then
      continue
    fi
    collect_missing_packages "$tool"
    if tool_has_hook "$tool" && ! hook_runs_last "$tool"; then
      break
    fi
  done
  if [[ ${#PACKAGES_TO_INSTALL[@]} -gt 1 ]]; then
    install_collected_packages
  fi
  PACKAGES_BEING_INSTALLED=""
}

# Adds the packages of one tool that aren't installed yet to PACKAGES_TO_INSTALL,
# TOOLS_TO_INSTALL and PACKAGES_BEING_INSTALLED. Adds nothing when the tool is
# installed, comes from another package manager, or has something wrong with its
# package: install_tool_package then says what.
#   $1: the tool
collect_missing_packages() {
  local tool="$1" package tool_has_missing_package=false
  local -a packages
  if print_tool_location "$tool" >/dev/null; then
    return 0
  fi
  # The same steps as in install_tool_package, but without messages.
  forget_packages_that_are_gone "$tool"
  set_tool_package "$tool"
  if [[ -z $TOOL_PACKAGE || $TOOL_PACKAGE_MANAGER != "$PKG_MANAGER" ]]; then
    return 0
  fi
  set_package_name_mistake
  if [[ -n $LINE_MISTAKE ]]; then
    return 0
  fi
  # A package that pacman doesn't have can come from the AUR, or not at all.
  if [[ $PKG_MANAGER == pacman && -n $(join_packages_not_in_pacman_repos "$TOOL_PACKAGE") ]]; then
    return 0
  fi

  # One array item per word, as in join_missing_packages.
  read -r -a packages <<<"$TOOL_PACKAGE"
  for package in "${packages[@]}"; do
    # Two tools can have the same package. The first one gets it, as when they are
    # installed one by one.
    if list_has_word "${PACKAGES_TO_INSTALL[*]-}" "$package" ||
      print_one_package_version "$PKG_MANAGER" "$package" >/dev/null; then
      continue
    fi
    PACKAGES_TO_INSTALL+=("$package")
    PACKAGES_BEING_INSTALLED+="$tool $PKG_MANAGER $package"$'\n'
    tool_has_missing_package=true
  done
  if [[ $tool_has_missing_package == true ]]; then
    TOOLS_TO_INSTALL+="${TOOLS_TO_INSTALL:+, }$tool"
  fi
}

# Installs PACKAGES_TO_INSTALL in one call, and remembers for each tool what was
# really installed. When the call fails, install_tool_package tries the ones that are
# still missing one by one, so that a wrong package only stops its own tool.
install_collected_packages() {
  local install_failed=false tool_in_progress="$WORK_IN_PROGRESS"
  if ! get_root_for_collected_packages; then
    return 0
  fi
  # For the message after Ctrl-C.
  WORK_IN_PROGRESS="the packages of $TOOLS_TO_INSTALL"
  if [[ $QUIET == true ]]; then
    show_packages_being_installed "$PKG_MANAGER" "${PACKAGES_TO_INSTALL[@]}"
  else
    log info "installing ${#PACKAGES_TO_INSTALL[@]} packages with $PKG_MANAGER in one go: ${PACKAGES_TO_INSTALL[*]}"
  fi

  # With --verbose the package manager's output shows, between two lines.
  if [[ $VERBOSE == true ]]; then
    printf '\n%s\n' "$(print_separator_line "installing ${#PACKAGES_TO_INSTALL[@]} packages ($PKG_MANAGER)")"
  fi
  run_package_manager install "$PKG_MANAGER" "${PACKAGES_TO_INSTALL[@]}" || install_failed=true
  if [[ $VERBOSE == true ]]; then
    printf '%s\n\n' "$(print_separator_line)"
  fi

  WORK_IN_PROGRESS="$tool_in_progress"
  if [[ $DRY_RUN == true ]]; then
    TOOLS_WITH_NEW_PACKAGES+=" ${TOOLS_TO_INSTALL//,/}"
    return 0
  fi
  # Also after a failure: some package managers have installed a part by then.
  remember_new_packages
  # Bash remembers where commands are. Forget that, to find the new ones.
  hash -r
  if [[ $install_failed == true ]]; then
    log warn "installing the packages in one go failed; trying what is missing one by one"
  fi
}

# Asks for the sudo password when the packages need root. Once for all of them. After
# a refusal, ROOT_WAS_REFUSED keeps sudo from asking again for each tool.
# Exit code: 1 when sudo isn't there or is refused.
get_root_for_collected_packages() {
  if [[ $DRY_RUN == true || $EUID -eq 0 || $ROOT_PASSWORD_WAS_ASKED == true ]] ||
    ! package_manager_uses_root "$PKG_MANAGER"; then
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    return 1
  fi
  if ! ask_sudo_password_because "$TOOLS_TO_INSTALL: packages to install with $PKG_MANAGER"; then
    ROOT_WAS_REFUSED=true
    return 1
  fi
}
