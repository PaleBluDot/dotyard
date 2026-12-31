# Answers questions about the tools: which ones exist, which ones go first, and
# which ones are used on this machine, or why not.

# true or false once has_graphical_interface has found out.
HAS_GRAPHICAL_INTERFACE=""

# Says whether a text is one of the lines in a list. An empty text never is.
#   $1: the text
#   $2: the list, one per line
is_line_in_list() {
  # The newlines on both sides make sure that only a whole line matches.
  [[ -n $1 && $'\n'$2$'\n' == *$'\n'"$1"$'\n'* ]]
}

# Prints every tool, one per line, in alphabetical order.
list_manifest_tools() {
  load_manifest
  printf '%s' "$MANIFEST_TOOL_NAMES"
}

# Prints every tool on one line, for "unknown tool" messages.
join_manifest_tool_names() {
  list_manifest_tools | paste -sd ' ' -
}

# Says whether there is a tool with this name.
#   $1: the name
tool_exists() {
  load_manifest
  is_line_in_list "$1" "$MANIFEST_TOOL_NAMES"
}

# Says whether a field of a tool has a certain value.
#   $1: the tool
#   $2: the end of the variable name, such as VALUE_gui
#   $3: the value
tool_field_equals() {
  load_manifest
  set_tool_variable_prefix "$1"
  local variable_name="${TOOL_VARIABLE_PREFIX}_$2"
  [[ ${!variable_name:-} == "$3" ]]
}

# Says whether a tool has a hook that runs on this machine.
#   $1: the tool
tool_has_hook() {
  tool_field_equals "$1" HAS_HOOK 1
}

# Says whether a tool is set up before the others.
#   $1: the tool
tool_has_high_priority() {
  tool_field_equals "$1" VALUE_priority high
}

# Says whether a tool needs a graphical interface and this machine has none.
#   $1: the tool
tool_misses_graphical_interface() {
  tool_field_equals "$1" VALUE_gui true && ! has_graphical_interface
}

# Says whether a tool is for this platform. It is when it has no platforms line.
#   $1: the tool
tool_is_for_this_platform() {
  local platform_name variable_name
  load_manifest
  set_tool_variable_prefix "$1"
  variable_name="${TOOL_VARIABLE_PREFIX}_VALUE_platforms"
  if [[ -z ${!variable_name:-} ]]; then
    return 0
  fi
  # Not quoted on purpose: one word for each platform.
  for platform_name in ${!variable_name}; do
    if list_has_word "$PLATFORM_KEYS" "$platform_name"; then
      return 0
    fi
  done
  return 1
}

# Says whether one of this platform's package managers can install a tool. It
# doesn't have to be on the machine yet.
#   $1: the tool
tool_has_package_here() {
  local manager
  load_manifest
  for manager in $PLATFORM_PACKAGE_MANAGERS; do
    if set_listed_package "$1" "$manager"; then
      return 0
    fi
  done
  return 1
}

# Says whether a tool is used on this machine: it is for this platform, and a
# package manager or the user's hook can install it.
#   $1: the tool
tool_is_used_here() {
  if tool_misses_graphical_interface "$1" || ! tool_is_for_this_platform "$1"; then
    return 1
  fi
  # The user's hook takes care of the platforms that have no package. Without a
  # package section, the default package counts everywhere. A tool that is only a
  # hook doesn't have that default.
  tool_has_hook "$1" || tool_has_package_here "$1" ||
    { tool_field_equals "$1" SOURCE_package "" && ! tool_field_equals "$1" IS_ONLY_HOOK 1; }
}

# Prints why a tool isn't used here, for messages.
#   $1: the tool
explain_why_not_used() {
  if tool_misses_graphical_interface "$1"; then
    echo "gui = true, and this machine has no graphical interface"
  elif ! tool_is_for_this_platform "$1"; then
    echo "its platforms line doesn't have this one"
  elif tool_field_equals "$1" IS_ONLY_HOOK 1; then
    echo "its hook isn't for this platform"
  else
    echo "no package manager here has it; $HOOK_HINT"
  fi
}

# Says whether this machine has a graphical interface. macOS and Windows always
# do. Linux does when a graphical session is running, or when it starts one by
# itself: then it also counts in an ssh session. Asks only once per run.
has_graphical_interface() {
  if [[ -z $HAS_GRAPHICAL_INTERFACE ]]; then
    HAS_GRAPHICAL_INTERFACE=false
    if [[ $DOTYARD_OS != linux || -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]]; then
      HAS_GRAPHICAL_INTERFACE=true
    elif [[ ${XDG_SESSION_TYPE:-} == x11 || ${XDG_SESSION_TYPE:-} == wayland ]]; then
      HAS_GRAPHICAL_INTERFACE=true
    elif command -v systemctl >/dev/null 2>&1 &&
      [[ $(systemctl get-default 2>/dev/null) == graphical.target ]]; then
      HAS_GRAPHICAL_INTERFACE=true
    fi
  fi
  [[ $HAS_GRAPHICAL_INTERFACE == true ]]
}
