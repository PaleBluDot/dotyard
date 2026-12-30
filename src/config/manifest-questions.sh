# Answers questions about the tools in manifest.yml: which ones exist, which
# ones go first, and which ones are used on this machine, or why not.

# Set by set_platform_value.
PLATFORM_VALUE=""

# Set by set_platform_rank.
PLATFORM_RANK=0

# true or false once has_graphical_interface has found out.
HAS_GRAPHICAL_INTERFACE=""

# Says whether a text is one of the lines in a list. An empty text never is.
#   $1: the text
#   $2: the list, one per line
is_line_in_list() {
  # The newlines on both sides make sure that only a whole line matches.
  [[ -n $1 && $'\n'$2$'\n' == *$'\n'"$1"$'\n'* ]]
}

# Prints every tool, one per line: in the order of manifest.yml, then the tools
# that have only a hook.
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

# Finds the value for this platform and puts it in PLATFORM_VALUE. The most
# specific one wins: arch, then linux, then all.
#   $1: the start of the variable names, such as MANIFEST_tool_git_PACKAGE
# Exit code: 1 when there is no value for this platform.
set_platform_value() {
  local platform variable_name
  PLATFORM_VALUE=""
  for platform in $PLATFORM_KEYS; do
    variable_name="$1_$platform"
    if [[ -n ${!variable_name:-} ]]; then
      # Every value starts with an = sign, to tell an empty one from none.
      PLATFORM_VALUE="${!variable_name#=}"
      return 0
    fi
  done
  return 1
}

# Puts in PLATFORM_RANK how well a platform name from manifest.yml fits this
# machine: 3 for its own name, 2 for linux, 1 for all, 0 when it doesn't fit.
#   $1: the platform name
set_platform_rank() {
  PLATFORM_RANK=0
  if [[ $1 == "$PLATFORM" ]]; then
    PLATFORM_RANK=3
  elif [[ $1 == linux && $DOTYARD_OS == linux ]]; then
    PLATFORM_RANK=2
  elif [[ $1 == all ]]; then
    PLATFORM_RANK=1
  fi
}

# Says whether a field of a tool has a value.
#   $1: the tool
#   $2: the end of the variable name, such as HAS_HOOK
tool_field_is_set() {
  load_manifest
  set_tool_variable_prefix "$1"
  local variable_name="${TOOL_VARIABLE_PREFIX}_$2"
  [[ -n ${!variable_name:-} ]]
}

# Says whether a tool has a hook that runs on this machine.
#   $1: the tool
tool_has_hook() {
  tool_field_is_set "$1" HAS_HOOK
}

# Says whether a tool is set up before the others.
#   $1: the tool
tool_has_high_priority() {
  tool_field_is_set "$1" PRIORITY
}

# Says whether a tool needs a graphical interface and this machine has none.
#   $1: the tool
tool_misses_graphical_interface() {
  tool_field_is_set "$1" NEEDS_GRAPHICAL_INTERFACE && ! has_graphical_interface
}

# Says whether a tool is used on this machine.
#   $1: the tool
tool_is_used_here() {
  if tool_misses_graphical_interface "$1"; then
    return 1
  fi
  # The user's hook takes care of the platforms that package: doesn't have.
  if tool_has_hook "$1"; then
    return 0
  fi
  # A tool that is only a hook has nothing left when that hook doesn't run here.
  if tool_field_is_set "$1" IS_ONLY_HOOK; then
    return 1
  fi
  # Without package: a tool only has links, and those work everywhere.
  if ! tool_field_is_set "$1" HAS_PACKAGE; then
    return 0
  fi
  # Otherwise package: needs an entry for this platform. An empty one (~) counts:
  # the tool is used here, there is just nothing to install.
  set_platform_value "${TOOL_VARIABLE_PREFIX}_PACKAGE"
}

# Prints why a tool isn't used here, for messages.
#   $1: the tool
explain_why_not_used() {
  if tool_misses_graphical_interface "$1"; then
    echo "gui: true, and this machine has no graphical interface"
  elif tool_field_is_set "$1" IS_ONLY_HOOK; then
    echo "its hook isn't for this platform"
  else
    echo "manifest.yml has no package for it here; $HOOK_HINT"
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
