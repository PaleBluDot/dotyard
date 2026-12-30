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
  # When all of it is gone, the package manager is chosen again.
  forget_packages_that_are_gone "$tool"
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
    log debug "$tool: not installed yet; nothing to install here, its hook handles it"
    return 0
  fi
  tool_command_name="$(print_tool_command "$tool")"
  log warn "$tool: $tool_command_name isn't installed, and dotyard has no package for it on ${PLATFORM:-this platform}; $HOOK_HINT"
  NEXT_STEPS+="$tool: install $tool_command_name (dotyard has no package for it on ${PLATFORM:-this platform})"$'\n'
}

# Prints which of several packages aren't installed, with commas between.
#   $1: the package manager
#   $2: the packages, with spaces between
join_missing_packages() {
  local manager="$1" package missing_packages=""
  local -a packages
  # Not "for package in $2": a * in a name could then match files.
  read -r -a packages <<<"$2"
  for package in "${packages[@]}"; do
    if ! print_one_package_version "$manager" "$package" >/dev/null; then
      missing_packages="${missing_packages:+$missing_packages, }$package"
    fi
  done
  echo "$missing_packages"
}

# Installs a tool's package and checks that the tool is there afterwards.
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
  install_packages "$tool" "$manager" "$package" || install_failed=true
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
  # Bash remembers where commands are. Forget that, to find the new one.
  hash -r
  if ! location="$(print_tool_location "$tool")"; then
    log error "$tool: $package installed, but $(print_tool_command "$tool") still isn't on PATH"
    return 1
  fi
  log success "$tool: installed $package: $location ($(print_installed_version "$tool"))"
}

# Installs the packages of a tool that aren't there yet, and remembers those. One
# that the user already had isn't remembered, so that unlink leaves it.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
# Exit code: 1 at the first one that failed.
install_packages() {
  local tool="$1" manager="$2" package
  local -a packages
  # One array item per word, as in join_missing_packages.
  read -r -a packages <<<"$3"
  for package in "${packages[@]}"; do
    if print_one_package_version "$manager" "$package" >/dev/null; then
      log debug "package $package: already installed"
      continue
    fi
    run_package_manager install "$manager" "$package" || return 1
    # Right away: the next one can fail, and this one is there already.
    if [[ $DRY_RUN != true ]]; then
      remember_package "$tool" "$manager" "$package"
    fi
  done
}

# Prints the packages that unlink and wipe would remove for a tool, with spaces
# between: the ones that dotyard installed and that are still there.
#   $1: the tool
join_packages_to_remove() {
  local manager package packages_to_remove=""
  while read -r manager package; do
    if [[ -n $package ]] && package_manager_has_package "$manager" "$package"; then
      packages_to_remove="${packages_to_remove:+$packages_to_remove }$package"
    fi
  done <<<"$(list_remembered_packages "$1")"
  echo "$packages_to_remove"
}

# Removes the packages that dotyard installed for a tool, without asking, each with
# the package manager that installed it. Any other package is the user's own, and
# stays.
#   $1: the tool
# Exit code: 1 when it failed.
remove_tool_package() {
  local tool="$1" tool_command_name remembered_line manager package a_package_was_removed=false
  local -a remembered_lines=()
  tool_command_name="$(print_tool_command "$tool")"
  # All lines first: a package manager in the loop could read the rest of them.
  while IFS= read -r remembered_line; do
    remembered_lines+=("$remembered_line")
  done < <(list_remembered_packages "$tool")
  if [[ ${#remembered_lines[@]} -eq 0 ]]; then
    log info "$tool: dotyard didn't install a package for it, so there is none to remove"
    return 0
  fi

  for remembered_line in "${remembered_lines[@]}"; do
    manager="${remembered_line%% *}"
    package="${remembered_line#* }"
    if package_manager_has_package "$manager" "$package"; then
      remove_remembered_package "$tool" "$manager" "$package" || return 1
      a_package_was_removed=true
    else
      log info "$tool: $manager doesn't have the package $package any more, or isn't here; left it alone"
      forget_package "$tool" "$manager" "$package"
    fi
  done

  if [[ $a_package_was_removed == true && $DRY_RUN != true ]]; then
    # Forget where commands were, or Bash still finds the removed one.
    hash -r
    if command -v "$tool_command_name" >/dev/null 2>&1; then
      log warn "$tool: $tool_command_name is still on PATH ($(command -v "$tool_command_name")); it may be installed another way too"
    fi
  fi
}

# Removes one package that dotyard installed, and forgets it.
#   $1: the tool
#   $2: the package manager
#   $3: the package
# Exit code: 1 when it failed.
remove_remembered_package() {
  local tool="$1" manager="$2" package="$3"
  if ! run_package_manager remove "$manager" "$package"; then
    log error "$tool: removing $package failed"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    forget_package "$tool" "$manager" "$package"
    log success "$tool: removed package $package"
  fi
}
