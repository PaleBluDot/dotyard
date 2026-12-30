# Installs or removes the package that belongs to one tool.
#
# This decides whether there is anything to do and reports how it went.
# package-manager.sh does the installing and removing.

# Installs a tool's package when the tool isn't installed yet.
#   $1: the tool
# Exit code: 1 when it failed.
install_tool_package() {
  local tool="$1" location
  if location="$(print_tool_location "$tool")"; then
    report_tool_already_installed "$tool" "$location"
    return 0
  fi
  # It isn't there any more, so the package manager is chosen again.
  forget_package "$tool"
  set_tool_package "$tool"
  if [[ -z $TOOL_PACKAGE ]]; then
    report_nothing_to_install "$tool"
    return 0
  fi
  install_missing_package "$tool" "$TOOL_PACKAGE_MANAGER" "$TOOL_PACKAGE"
}

# Says that a tool is installed, where, and which version.
#   $1: the tool
#   $2: where it is, from print_tool_location
report_tool_already_installed() {
  local tool="$1" location="$2"
  # The quiet screens don't show this message, so don't look up the version for
  # it: some tools have to be started for that, which can take a second.
  if [[ $QUIET == true && $VERBOSE != true ]]; then
    log unchanged "$tool: already installed: $location"
  else
    log unchanged "$tool: already installed: $location ($(print_installed_version "$tool"))"
  fi
}

# Says that a tool is missing and that there is no package for it here.
# That is a next step for the user, unless the tool's hook takes care of it.
#   $1: the tool
report_nothing_to_install() {
  local tool="$1" tool_command_name
  if tool_has_hook "$tool"; then
    log debug "$tool: not installed yet; nothing to install here, hooks/$tool.sh handles it"
    return 0
  fi
  tool_command_name="$(print_tool_command "$tool")"
  log warn "$tool: $tool_command_name isn't installed, and dotyard has no package for it on ${PLATFORM:-this platform}"
  NEXT_STEPS+="$tool: install $tool_command_name (dotyard has no package for it on ${PLATFORM:-this platform})"$'\n'
}

# Prints which of several packages aren't installed, with commas between.
#   $1: the package manager
#   $2: the packages, with spaces between
join_missing_packages() {
  local manager="$1" package missing_packages=""
  for package in $2; do
    if ! print_one_package_version "$manager" "$package" >/dev/null; then
      missing_packages="${missing_packages:+$missing_packages, }$package"
    fi
  done
  echo "$missing_packages"
}

# Installs a tool's package, remembers the package manager for unlink, and checks
# that the tool is there afterwards.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
# Exit code: 1 when it failed.
install_missing_package() {
  local tool="$1" manager="$2" package="$3" location install_failed=false
  if [[ $package == *" "* ]]; then
    log info "$tool: not installed ($(join_missing_packages "$manager" "$package") missing), installing it"
  else
    log info "$tool: not installed, installing package $package"
  fi

  # With --verbose the package manager's output shows, between two lines.
  if [[ $VERBOSE == true ]]; then
    printf '\n%s\n' "$(print_separator_line "installing $tool ($manager)")"
  fi
  install_packages "$manager" "$package" || install_failed=true
  if [[ $VERBOSE == true ]]; then
    printf '%s\n\n' "$(print_separator_line)"
  fi

  if [[ $install_failed == true ]]; then
    log error "$tool: installing $package failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  remember_package "$tool" "$manager" "$package"
  # Bash remembers where commands are. Forget that, to find the new one.
  hash -r
  if ! location="$(print_tool_location "$tool")"; then
    log error "$tool: $package installed, but $(print_tool_command "$tool") still isn't on PATH"
    return 1
  fi
  log success "$tool: installed $package: $location ($(print_installed_version "$tool"))"
}

# Says whether there is something to remove for a tool. With several packages,
# one that is installed is enough.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
tool_has_installed_package() {
  local tool="$1" manager="$2" package
  if [[ $3 != *" "* ]]; then
    tool_is_installed "$tool"
    return
  fi
  for package in $3; do
    if print_one_package_version "$manager" "$package" >/dev/null; then
      return 0
    fi
  done
  return 1
}

# Removes a tool's package, without asking, with the package manager that
# installed it.
#   $1: the tool
# Exit code: 1 when it failed.
remove_tool_package() {
  local tool="$1" tool_command_name manager package
  tool_command_name="$(print_tool_command "$tool")"
  set_tool_package "$tool"
  manager="$TOOL_PACKAGE_MANAGER"
  package="$TOOL_PACKAGE"

  if [[ -z $package ]]; then
    log info "$tool: no package to remove here; if you installed it by hand, remove it the same way"
    return 0
  fi
  if ! tool_has_installed_package "$tool" "$manager" "$package"; then
    log info "$tool: $tool_command_name isn't installed; nothing to remove"
    return 0
  fi

  if ! remove_packages "$manager" "$package"; then
    log error "$tool: removing $package failed"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  forget_package "$tool"
  # Forget where commands were, or Bash still finds the removed one.
  hash -r
  if command -v "$tool_command_name" >/dev/null 2>&1; then
    log warn "$tool: $package removed, but $tool_command_name is still on PATH ($(command -v "$tool_command_name")); it may be installed another way too"
  else
    log success "$tool: removed package $package"
  fi
}
