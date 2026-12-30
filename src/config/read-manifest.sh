# Reads manifest.yml and the hooks, once per run.
#
# The answers are kept in CFG_ variables (listed below). The functions here
# say which tools exist, which ones go first, and which ones are used on this
# machine, or why not.

# Every field the script needs comes out of one yq call and is kept in
# shell variables, so asking for a tool's package or links costs nothing
# (one yq call per question made update take ~17 s, and the interactive
# screens ~3 min).
#   MANIFEST_TOOL_NAMES               tool names: manifest.yml order, then hook-only ones
#   CFG_<id>_PRIO           "high" (priority: high, or PRIORITY=high in the hook)
#   CFG_<id>_HASPKG         1 when the tool has package:
#   CFG_<id>_P_<platform>   "=name" for a package: entry (a list space-separated;
#                           "=" alone for ~: nothing to install there)
#   CFG_<id>_C_<platform>   "=name" for a command: entry (all = a plain command:)
#   CFG_<id>_L              links: "src platform dest" lines (all = one dest)
#   CFG_<id>_K              clones: "repo dest" lines
#   CFG_<id>_HOOK           1 when hooks/<tool>.sh exists
# Records use the unit separator (\x1f) between fields: tabs would collapse
# empty fields when read.
MANIFEST_LOADED=false
MANIFEST_TOOL_NAMES=""
readonly FIELD_SEPARATOR=$'\x1f'

# A name as a variable-name part: letters and digits kept, anything else
# as _<hex> (chromium-flags.conf -> chromium_2dflags_2econf). Into VARIABLE_NAME_PART.
VARIABLE_NAME_PART=""
set_variable_name_part() {
  local name="$1" id="" char i
  # Most names are letters and digits only: nothing to convert.
  if [[ $name != *[!A-Za-z0-9]* ]]; then
    VARIABLE_NAME_PART="$name"
    return 0
  fi
  for ((i = 0; i < ${#name}; i++)); do
    char="${name:i:1}"
    case "$char" in
      [A-Za-z0-9]) id+="$char" ;;
      *)
        # printf -v: no $(…) fork for every character of a long path.
        printf -v char '_%02x' "'$char"
        id+="$char"
        ;;
    esac
  done
  VARIABLE_NAME_PART="$id"
}

# A tool's variable-name part, into TOOL_VARIABLE_PREFIX (the last one is remembered).
TOOL_VARIABLE_PREFIX_FOR=""
TOOL_VARIABLE_PREFIX=""
set_tool_variable_prefix() {
  if [[ $1 == "$TOOL_VARIABLE_PREFIX_FOR" ]]; then
    return 0
  fi
  set_variable_name_part "$1"
  TOOL_VARIABLE_PREFIX_FOR="$1"
  TOOL_VARIABLE_PREFIX="MANIFEST_tool_$VARIABLE_NAME_PART"
}

load_manifest() {
  if [[ $MANIFEST_LOADED == true ]]; then
    return 0
  fi
  local dump line kind tool a b c var field_name
  # Marked loaded only once yq has read the file: doctor installs yq first.
  # The whole list after "as $v |" is in ( ): yq binds $v only for the
  # first item of a bare comma list. Every output uses . (the H line its
  # tag): a string made only of literals and $vars is printed even when
  # the select before it let nothing through.
  dump="$(query_yaml '.tools // {} | to_entries | .[] | .key as $t | .value as $v | (
    ("T\t" + $t + "\t" + (($v.priority // "") | tostring) + "\t" + (($v.gui // false) | tostring)),
    ($v.package | select(tag == "!!map" or tag == "!!str" or tag == "!!seq") | "H\t" + $t + "\t" + (. | tag)),
    ($v.package | select(tag == "!!str") | "P\t" + $t + "\tall\t" + .),
    ($v.package | select(tag == "!!seq") | "P\t" + $t + "\tall\t" + join(" ")),
    ($v.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) == "!!seq") | "P\t" + $t + "\t" + .key + "\t" + (.value | join(" "))),
    ($v.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) == "!!null") | "P\t" + $t + "\t" + .key + "\t"),
    ($v.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) != "!!seq" and (.value | tag) != "!!null" and (.value | tag) != "!!map") | "P\t" + $t + "\t" + .key + "\t" + (.value | tostring)),
    ($v.command | select(tag == "!!str") | "C\t" + $t + "\tall\t" + .),
    ($v.command | select(tag == "!!map") | to_entries | .[] | "C\t" + $t + "\t" + .key + "\t" + (.value | tostring)),
    ($v.links | select(tag == "!!map") | to_entries | .[] | .key as $s |
      ((.value | select(tag == "!!str") | "L\t" + $t + "\t" + $s + "\tall\t" + .),
       (.value | select(tag == "!!map") | to_entries | .[] | "L\t" + $t + "\t" + $s + "\t" + .key + "\t" + ((.value // "") | tostring)))),
    ($v.clone | select(tag == "!!map") | to_entries | .[] | "K\t" + $t + "\t" + .key + "\t" + ((.value // "") | tostring)) )' 2>/dev/null)" || return 0
  MANIFEST_LOADED=true
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    line="${line//$'\t'/$FIELD_SEPARATOR}"
    IFS="$FIELD_SEPARATOR" read -r kind tool a b c <<<"$line"
    set_tool_variable_prefix "$tool"
    case "$kind" in
      T)
        MANIFEST_TOOL_NAMES+="$tool"$'\n'
        if [[ $a == high ]]; then
          printf -v "${TOOL_VARIABLE_PREFIX}_PRIORITY" 'high'
        fi
        if [[ $b == true ]]; then
          printf -v "${TOOL_VARIABLE_PREFIX}_NEEDS_GRAPHICAL_INTERFACE" '1'
        fi
        ;;
      H) printf -v "${TOOL_VARIABLE_PREFIX}_HAS_PACKAGE" '1' ;;
      # Platform keys are plain words; anything else is left for doctor.
      P | C)
        field_name=PACKAGE
        if [[ $kind == C ]]; then
          field_name=COMMAND
        fi
        if [[ $a =~ ^[A-Za-z0-9_]+$ ]]; then
          printf -v "${TOOL_VARIABLE_PREFIX}_${field_name}_$a" '=%s' "$b"
        fi
        ;;
      L)
        var="${TOOL_VARIABLE_PREFIX}_LINKS"
        printf -v "$var" '%s%s\n' "${!var:-}" "$a$FIELD_SEPARATOR$b$FIELD_SEPARATOR$c"
        ;;
      K)
        var="${TOOL_VARIABLE_PREFIX}_CLONES"
        printf -v "$var" '%s%s\n' "${!var:-}" "$a$FIELD_SEPARATOR$b"
        ;;
    esac
  done <<<"$dump"

  # Hooks: config/dotfiles/hooks/<tool>.sh. A hook with no manifest.yml
  # entry is a tool of its own (after the others, by name).
  local hook name high=""
  if [[ -n $HOOKS_DIR && -d $HOOKS_DIR ]]; then
    high="$(grep -l '^PRIORITY=high' "$HOOKS_DIR"/*.sh 2>/dev/null)" || true
    for hook in "$HOOKS_DIR"/*.sh; do
      [[ -f $hook ]] || continue
      name="${hook##*/}"
      name="${name%.sh}"
      set_tool_variable_prefix "$name"
      printf -v "${TOOL_VARIABLE_PREFIX}_HAS_HOOK" '1'
      if [[ $'\n'$high$'\n' == *$'\n'"$hook"$'\n'* ]]; then
        printf -v "${TOOL_VARIABLE_PREFIX}_PRIORITY" 'high'
      fi
      if ! tool_exists "$name"; then
        MANIFEST_TOOL_NAMES+="$name"$'\n'
      fi
    done
  fi
}

# Read manifest.yml and the hooks again (update, after the pull).
reload_manifest() {
  local var
  # compgen -v lists the variables with that prefix (Bash 3.2 has it too).
  for var in $(compgen -v MANIFEST_tool_) $(compgen -v LINK_SOURCE_CONTENT_); do
    unset "$var"
  done
  MANIFEST_LOADED=false
  MANIFEST_TOOL_NAMES=""
  TOOL_VARIABLE_PREFIX_FOR=""
  load_manifest
}

# Every tool, one per line: manifest.yml order, then hook-only ones.
list_manifest_tools() {
  load_manifest
  printf '%s' "$MANIFEST_TOOL_NAMES"
}

# True when the name is a tool (in manifest.yml or a hook).
tool_exists() {
  load_manifest
  [[ $'\n'$MANIFEST_TOOL_NAMES == *$'\n'"$1"$'\n'* ]]
}

# Every tool, space-separated, for "unknown tool" messages.
join_manifest_tool_names() {
  list_manifest_tools | paste -sd ' ' -
}

# This platform's entry in a per-platform map (package:, command:, a link's
# dests): its own key (arch, mac…), then linux (on Linux), then all.
# $1 is the variable prefix (MANIFEST_tool_fd_P); the value goes into PLATFORM_VALUE.
# Returns 1 when no key matches. PLATFORM_KEYS is set by detect_platform.
PLATFORM_VALUE=""
set_platform_value() {
  local key var
  PLATFORM_VALUE=""
  for key in $PLATFORM_KEYS; do
    var="$1_$key"
    if [[ -n ${!var:-} ]]; then
      PLATFORM_VALUE="${!var#=}"
      return 0
    fi
  done
  return 1
}

# A link's rank for this platform: its own key 3, linux 2, all 1, else 0.
set_platform_rank() {
  case "$1" in
    "$PLATFORM") PLATFORM_RANK=3 ;;
    linux) if [[ $DOTYARD_OS == linux ]]; then PLATFORM_RANK=2; else PLATFORM_RANK=0; fi ;;
    all) PLATFORM_RANK=1 ;;
    *) PLATFORM_RANK=0 ;;
  esac
}
PLATFORM_RANK=0

tool_has_hook() {
  load_manifest
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_HAS_HOOK"
  [[ -n ${!var:-} ]]
}

tool_has_high_priority() {
  load_manifest
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_PRIORITY"
  [[ ${!var:-} == high ]]
}

# True when the tool is used on this platform: it has a hook (the hook
# handles the platforms package: doesn't list), or no package: at all
# (links only), or a package: entry for this platform (~ included).
tool_is_used_here() {
  load_manifest
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_NEEDS_GRAPHICAL_INTERFACE"
  if [[ -n ${!var:-} ]] && ! has_graphical_interface; then
    return 1
  fi
  var="${TOOL_VARIABLE_PREFIX}_HAS_HOOK"
  if [[ -n ${!var:-} ]]; then
    return 0
  fi
  var="${TOOL_VARIABLE_PREFIX}_HAS_PACKAGE"
  if [[ -z ${!var:-} ]]; then
    return 0
  fi
  set_platform_value "${TOOL_VARIABLE_PREFIX}_PACKAGE"
}

# gui: true in manifest.yml = the tool only works in a graphical session.
# This machine has a graphical interface: macOS and Windows always; Linux
# when a graphical session is running or the system boots into one
# (graphical.target), so an ssh session into a desktop machine counts too.
# Worked out once per run (HAS_GRAPHICAL_INTERFACE).
HAS_GRAPHICAL_INTERFACE=""
has_graphical_interface() {
  if [[ -z $HAS_GRAPHICAL_INTERFACE ]]; then
    HAS_GRAPHICAL_INTERFACE=true
    if [[ $DOTYARD_OS == linux && -z ${WAYLAND_DISPLAY:-}${DISPLAY:-} &&
      ${XDG_SESSION_TYPE:-} != x11 && ${XDG_SESSION_TYPE:-} != wayland ]] &&
      ! { command -v systemctl >/dev/null 2>&1 && [[ $(systemctl get-default 2>/dev/null) == graphical.target ]]; }; then
      HAS_GRAPHICAL_INTERFACE=false
    fi
  fi
  [[ $HAS_GRAPHICAL_INTERFACE == true ]]
}

# Why a tool isn't used here, for status and link.
explain_why_not_used() {
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_NEEDS_GRAPHICAL_INTERFACE"
  if [[ -n ${!var:-} ]] && ! has_graphical_interface; then
    echo "gui: true, and this machine has no graphical interface"
  else
    echo "manifest.yml has no package for it here"
  fi
}
