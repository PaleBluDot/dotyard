# Installs or removes the package that belongs to one tool.
#
# This decides whether there is anything to do and reports how it went.
# package-manager.sh does the installing and removing.

# Install one tool's package if it's missing. A tool with nothing to
# install here (~, no package:) is only checked: missing = a warning and a
# next step, unless its hook installs it or says how.
install_tool_package() {
  local tool="$1" cmd_name package path
  cmd_name="$(print_tool_command "$tool")"
  package="$(print_tool_package "$tool")"

  if path="$(print_tool_location "$tool")"; then
    # The interactive screens hide this line (log file only), so skip the
    # version there: for a tool without a package it means starting the
    # program (cspell --version takes ~1 s).
    if [[ $QUIET == true && $VERBOSE != true ]]; then
      log success "$tool: already installed: $path"
    else
      log success "$tool: already installed: $path ($(print_installed_version "$tool"))"
    fi
    return 0
  fi
  if [[ -z $package ]]; then
    if tool_has_hook "$tool"; then
      log debug "$tool: not installed yet; nothing to install here, hooks/$tool.sh handles it"
    else
      log warn "$tool: $cmd_name isn't installed, and manifest.yml has nothing to install it on ${PLATFORM:-this platform}"
      NEXT_STEPS+="$tool: install $cmd_name (manifest.yml has nothing to install it on ${PLATFORM:-this platform})"$'\n'
    fi
    return 0
  fi

  if [[ $package == *" "* ]]; then
    local name missing=""
    for name in $package; do
      if ! print_one_package_version "$name" >/dev/null; then
        missing="${missing:+$missing, }$name"
      fi
    done
    log info "$tool: not installed ($missing missing), installing it"
  else
    log info "$tool: not installed, installing package $package"
  fi
  # -v: the package manager's output in its own block, easy to tell apart.
  if [[ $VERBOSE == true ]]; then
    printf '\n%s\n' "$(print_separator_line "installing $tool ($PKG_MANAGER)")"
  fi
  local installed=true
  if ! install_packages "$package"; then
    installed=false
  fi
  if [[ $VERBOSE == true ]]; then
    printf '%s\n\n' "$(print_separator_line)"
  fi
  if [[ $installed != true ]]; then
    log error "$tool: installing $package failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  hash -r
  if ! path="$(print_tool_location "$tool")"; then
    log error "$tool: $package installed, but $cmd_name still isn't on PATH"
    return 1
  fi
  log success "$tool: installed $package: $path ($(print_installed_version "$tool"))"
}

# Remove one tool's package (no question: unlink always removes it).
# Returns 1 when removing failed, so the tool stays linked and in config.yml.
remove_tool_package() {
  local tool="$1" cmd_name package
  cmd_name="$(print_tool_command "$tool")"
  package="$(print_tool_package "$tool")"

  if [[ -z $package ]]; then
    log info "$tool: no package to remove here; if you installed it by hand, remove it the same way"
    return 0
  fi
  # Several packages: remove whichever are installed (remove_packages skips the rest).
  local name any=false
  if [[ $package == *" "* ]]; then
    for name in $package; do
      if print_one_package_version "$name" >/dev/null; then
        any=true
      fi
    done
  elif [[ $(_tool_installed "$tool") == true ]]; then
    any=true
  fi
  if [[ $any != true ]]; then
    log info "$tool: $cmd_name isn't installed; nothing to remove"
    return 0
  fi

  if ! remove_packages "$package"; then
    log error "$tool: removing $package failed"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  hash -r
  if command -v "$cmd_name" >/dev/null 2>&1; then
    log warn "$tool: $package removed, but $cmd_name is still on PATH ($(command -v "$cmd_name")); it may be installed another way too"
  else
    log success "$tool: removed package $package"
  fi
}
