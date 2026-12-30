# Says whether a tool is installed and linked, its version, and where it is.
#
# Nothing is changed here.
#
# A tool's name can come from the dotfiles repo, and somebody else can have made
# that. So its command is looked up with print_program_path, which only finds
# programs on PATH, and a program is only started for a tool that dotyard or the
# user knows.

# Prints the full path of a program on PATH. command -v would also find dotyard's
# own functions and Bash's builtins.
#   $1: the command
# Exit code: 1 when there is no such program.
print_program_path() {
  local program_path
  # type -aP prints every match on PATH, also files that can't be run.
  while IFS= read -r program_path; do
    # PATH can have a relative folder in it, such as "." or "bin". What is in that
    # depends on where dotyard runs, and that can be the dotfiles repo.
    if [[ $program_path == /* && -f $program_path && -x $program_path ]]; then
      echo "$program_path"
      return 0
    fi
  done < <(type -aP "$1")
  return 1
}

# Says whether a tool is installed: its command is there, or the package manager
# has its package. Apps such as 1Password have no command. A tool with several
# packages needs all of them.
#   $1: the tool
tool_is_installed() {
  local tool="$1" manager package
  set_tool_package "$tool"
  manager="$TOOL_PACKAGE_MANAGER"
  package="$TOOL_PACKAGE"
  if [[ $package != *" "* ]]; then
    set_tool_command "$tool"
    if print_program_path "$TOOL_COMMAND" >/dev/null; then
      return 0
    fi
  fi
  [[ -n $package ]] && print_package_version "$manager" "$package" >/dev/null
}

# Prints where an installed tool was found: the path of its command, or its
# package, such as "brew package 1password".
#   $1: the tool
# Exit code: 1 when it isn't installed.
print_tool_location() {
  local tool="$1" command_path manager package
  set_tool_package "$tool"
  manager="$TOOL_PACKAGE_MANAGER"
  package="$TOOL_PACKAGE"
  if [[ $package == *" "* ]]; then
    print_package_version "$manager" "$package" >/dev/null || return 1
    echo "$manager packages ${package// /, }"
    return 0
  fi
  if command_path="$(print_program_path "$(print_tool_command "$tool")")"; then
    echo "$command_path"
    return 0
  fi
  if [[ -n $package ]] && print_package_version "$manager" "$package" >/dev/null; then
    echo "$manager package $package"
    return 0
  fi
  return 1
}

# Says whether a tool may be started to ask for its version: dotyard ships a
# manifest for it, or the user wrote a section for it in dotyard.conf. Any other
# tool is only a name in the dotfiles repo. That can be the name of a program that
# does harm, because some programs ignore --version and just do their work.
#   $1: the tool
tool_may_be_asked_for_version() {
  local line_number tool rest
  load_manifest
  if [[ -f $SHIPPED_MANIFESTS_FOLDER/$1.conf ]]; then
    return 0
  fi
  # Only a section such as [[git.link]] has the tool in the second field. A name
  # in [[tools]] doesn't count: dotyard puts those there itself.
  while IFS="$CONF_SEPARATOR" read -r line_number tool rest; do
    if [[ $tool == "$1" ]]; then
      return 0
    fi
  done <<<"$MACHINE_CONFIG_LINES"
  return 1
}

# Prints the version of an installed tool. The package manager knows it for a
# tool with a package. Only without one is the tool itself asked: some programs
# don't know --version and open a window instead. Prints "unknown" for a tool that
# may not be started for this.
#   $1: the tool
print_installed_version() {
  local tool="$1" version
  set_tool_package "$tool"
  if [[ -n $TOOL_PACKAGE ]] && version="$(print_package_version "$TOOL_PACKAGE_MANAGER" "$TOOL_PACKAGE")"; then
    echo "$version"
    return 0
  fi
  if tool_may_be_asked_for_version "$tool"; then
    print_command_version "$(print_tool_command "$tool")"
  else
    echo "unknown"
  fi
}

# Asks a command for its version and prints it: 4.32.0 when the answer is
# "aether 4.32.0". Without a number in the answer it prints the whole first
# line, and "unknown" when there is no answer or no such program.
#   $1: the command
print_command_version() {
  local command_path answer version_number
  # Run the path that was found, never the name: Bash would run a function of
  # dotyard with that name first.
  if ! command_path="$(print_program_path "$1")"; then
    echo "unknown"
    return 0
  fi
  # </dev/null, so a program that doesn't know --version can't wait for input.
  if ! answer="$("$command_path" --version </dev/null 2>&1)" || [[ -z $answer ]]; then
    echo "unknown"
    return 0
  fi
  # Only the first line.
  answer="${answer%%$'\n'*}"
  # The first thing that looks like 1.2 or 1.2.3-beta.
  version_number="$(grep -oE '[0-9]+(\.[0-9]+)+[^ ,()]*' <<<"$answer" | head -n 1)" || true
  echo "${version_number:-$answer}"
}

# Prints "tool (version)" for the summary of a run. In a dry run, a tool that
# isn't installed gets the version that would be installed.
#   $1: the tool
print_tool_with_version() {
  local tool="$1"
  if tool_is_installed "$tool"; then
    print_name_with_version "$tool" "$(print_installed_version "$tool")"
  elif [[ $DRY_RUN == true && -n $TOOL_PACKAGE ]]; then
    # tool_is_installed has set these two.
    print_name_with_version "$tool" "$(print_available_version "$TOOL_PACKAGE_MANAGER" "$TOOL_PACKAGE")"
  else
    echo "$tool"
  fi
}

# true when a config file of the tool has a reference to a secret. Set by tool_is_linked.
TOOL_HAS_SECRETS=false

# Says whether every link of a tool is in place. A tool without links counts as
# linked.
#   $1: the tool
# Sets: TOOL_HAS_SECRETS, because it looks at every link anyway.
tool_is_linked() {
  local tool="$1" source destination all_linked=true
  TOOL_HAS_SECRETS=false
  while IFS=$'\t' read -r source destination; do
    set_link_state "$source" "$destination"
    if [[ $LINK_HAS_SECRETS == true ]]; then
      TOOL_HAS_SECRETS=true
    fi
    log debug "$tool: $(shown_destination_path "$destination") is $LINK_STATE"
    if ! link_state_is_good "$LINK_STATE"; then
      all_linked=false
    fi
  done < <(list_tool_links "$tool")
  [[ $all_linked == true ]]
}
