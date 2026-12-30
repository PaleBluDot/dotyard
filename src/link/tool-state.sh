# Says whether a tool is installed and linked, its version, and where it is.
#
# Nothing is changed here.

# Installed version of a tool. Asks the package manager when the tool has a
# package, which never starts the program: some programs don't know
# --version and open a window instead (xdg-terminal-exec opens a
# terminal). Tools without a package fall back to "<command> --version".
print_installed_version() {
  local tool="$1" package version
  package="$(print_tool_package "$tool")"
  if [[ -n $package ]] && version="$(print_package_version "$package")"; then
    echo "$version"
    return 0
  fi
  print_command_version "$(print_tool_command "$tool")"
}

# Fallback version (plan Section 8): first line of "<command> --version".
# </dev/null so a tool that ignores --version can't sit waiting for input.
# Only the version number when the line has one ("aether 4.32.0" -> 4.32.0,
# "aerospace CLI client version: 0.21.3-Beta d56e…" -> 0.21.3-Beta).
print_command_version() {
  local cmd_name="$1" output number
  if output="$("$cmd_name" --version </dev/null 2>&1)" && [[ -n $output ]]; then
    output="${output%%$'\n'*}"
    number="$(grep -oE '[0-9]+(\.[0-9]+)+[^ ,()]*' <<<"$output" | head -n 1)" || true
    echo "${number:-$output}"
  else
    echo "unknown"
  fi
}

# Where an installed tool was found: its command's path, else the package
# manager's record ("brew package 1password"). Apps like the 1Password
# desktop app have no command on PATH, but the package manager knows them.
# Returns 1 when neither finds it.
# A tool with several packages (1password: the app and the CLI) counts as
# installed only when the package manager has every one of them.
print_tool_location() {
  local tool="$1" path package
  package="$(print_tool_package "$tool")"
  if [[ $package == *" "* ]]; then
    if print_package_version "$package" >/dev/null; then
      echo "$PKG_MANAGER packages ${package// /, }"
      return 0
    fi
    return 1
  fi
  if path="$(command -v "$(print_tool_command "$tool")" 2>/dev/null)"; then
    echo "$path"
    return 0
  fi
  if [[ -n $package ]] && print_package_version "$package" >/dev/null; then
    echo "$PKG_MANAGER package $package"
    return 0
  fi
  return 1
}

# "true" when the tool is installed (print_tool_location finds it).
_tool_installed() {
  if tool_is_installed "$1"; then
    echo true
  else
    echo false
  fi
}

# The same test as print_tool_location, as a return code, without its $(…).
tool_is_installed() {
  local tool="$1" package
  set_tool_package "$tool"
  package="$TOOL_PACKAGE"
  if [[ $package == *" "* ]]; then
    print_package_version "$package" >/dev/null
    return
  fi
  set_tool_command "$tool"
  if command -v "$TOOL_COMMAND" >/dev/null 2>&1; then
    return 0
  fi
  [[ -n $package ]] && print_package_version "$package" >/dev/null
}

# "true" when every link is in place (directly or through a linked parent).
_tool_linked() {
  if tool_is_linked "$1"; then
    echo true
  else
    echo false
  fi
}

# _tool_linked as a return code.
tool_is_linked() {
  local tool="$1" src dest result=0
  while IFS=$'\t' read -r src dest; do
    set_link_state "$tool" "$src" "$dest"
    log debug "$tool: $(shown_destination_path "$dest") is $LINK_STATE"
    case "$LINK_STATE" in
      linked | linked-parent | injected | copied) ;;
      *) result=1 ;;
    esac
  done < <(list_tool_links "$tool")
  return "$result"
}
