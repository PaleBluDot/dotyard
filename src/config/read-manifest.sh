# Reads manifest.yml and the hooks, once per run.
#
# The answers are kept in CFG_ variables (listed below). The functions here
# say which tools exist, which ones go first, and which ones are used on this
# machine, or why not.

# Every field the script needs comes out of one yq call and is kept in
# shell variables, so asking for a tool's package or links costs nothing
# (one yq call per question made update take ~17 s, and the interactive
# screens ~3 min).
#   CFG_TOOLS               tool names: manifest.yml order, then hook-only ones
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
CFG_LOADED=false
CFG_TOOLS=""
readonly CFG_SEP=$'\x1f'

# A name as a variable-name part: letters and digits kept, anything else
# as _<hex> (chromium-flags.conf -> chromium_2dflags_2econf). Into NAME_ID.
NAME_ID=""
_name_id() {
  local name="$1" id="" char i
  # Most names are letters and digits only: nothing to convert.
  if [[ $name != *[!A-Za-z0-9]* ]]; then
    NAME_ID="$name"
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
  NAME_ID="$id"
}

# A tool's variable-name part, into CFG_ID (the last one is remembered).
CFG_ID_FOR=""
CFG_ID=""
_cfg_id() {
  if [[ $1 == "$CFG_ID_FOR" ]]; then
    return 0
  fi
  _name_id "$1"
  CFG_ID_FOR="$1"
  CFG_ID="t_$NAME_ID"
}

_cfg_load() {
  if [[ $CFG_LOADED == true ]]; then
    return 0
  fi
  local dump line kind tool a b c var
  # Marked loaded only once yq has read the file: doctor installs yq first.
  # The whole list after "as $v |" is in ( ): yq binds $v only for the
  # first item of a bare comma list. Every output uses . (the H line its
  # tag): a string made only of literals and $vars is printed even when
  # the select before it let nothing through.
  dump="$(_yq '.tools // {} | to_entries | .[] | .key as $t | .value as $v | (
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
  CFG_LOADED=true
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    line="${line//$'\t'/$CFG_SEP}"
    IFS="$CFG_SEP" read -r kind tool a b c <<<"$line"
    _cfg_id "$tool"
    case "$kind" in
      T)
        CFG_TOOLS+="$tool"$'\n'
        if [[ $a == high ]]; then
          printf -v "CFG_${CFG_ID}_PRIO" 'high'
        fi
        if [[ $b == true ]]; then
          printf -v "CFG_${CFG_ID}_GUI" '1'
        fi
        ;;
      H) printf -v "CFG_${CFG_ID}_HASPKG" '1' ;;
      # Platform keys are plain words; anything else is left for doctor.
      P | C)
        if [[ $a =~ ^[A-Za-z0-9_]+$ ]]; then
          printf -v "CFG_${CFG_ID}_${kind}_$a" '=%s' "$b"
        fi
        ;;
      L)
        var="CFG_${CFG_ID}_L"
        printf -v "$var" '%s%s\n' "${!var:-}" "$a$CFG_SEP$b$CFG_SEP$c"
        ;;
      K)
        var="CFG_${CFG_ID}_K"
        printf -v "$var" '%s%s\n' "${!var:-}" "$a$CFG_SEP$b"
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
      _cfg_id "$name"
      printf -v "CFG_${CFG_ID}_HOOK" '1'
      if [[ $'\n'$high$'\n' == *$'\n'"$hook"$'\n'* ]]; then
        printf -v "CFG_${CFG_ID}_PRIO" 'high'
      fi
      if ! _tool_exists "$name"; then
        CFG_TOOLS+="$name"$'\n'
      fi
    done
  fi
}

# Read manifest.yml and the hooks again (update, after the pull).
_cfg_reload() {
  local var
  # compgen -v lists the variables with that prefix (Bash 3.2 has it too).
  for var in $(compgen -v CFG_t_) $(compgen -v CFG_F_); do
    unset "$var"
  done
  CFG_LOADED=false
  CFG_TOOLS=""
  CFG_ID_FOR=""
  _cfg_load
}

# Every tool, one per line: manifest.yml order, then hook-only ones.
manifest_tools() {
  _cfg_load
  printf '%s' "$CFG_TOOLS"
}

# True when the name is a tool (in manifest.yml or a hook).
_tool_exists() {
  _cfg_load
  [[ $'\n'$CFG_TOOLS == *$'\n'"$1"$'\n'* ]]
}

# Every tool, space-separated, for "unknown tool" messages.
_tool_names() {
  manifest_tools | paste -sd ' ' -
}

# This platform's entry in a per-platform map (package:, command:, a link's
# dests): its own key (arch, mac…), then linux (on Linux), then all.
# $1 is the variable prefix (CFG_t_fd_P); the value goes into PICKED.
# Returns 1 when no key matches. PLATFORM_KEYS is set by detect_os.
PICKED=""
_cfg_pick() {
  local key var
  PICKED=""
  for key in $PLATFORM_KEYS; do
    var="$1_$key"
    if [[ -n ${!var:-} ]]; then
      PICKED="${!var#=}"
      return 0
    fi
  done
  return 1
}

# A link's rank for this platform: its own key 3, linux 2, all 1, else 0.
_platform_rank() {
  case "$1" in
    "$PLATFORM") PLATFORM_RANK=3 ;;
    linux) if [[ $DOTYARD_OS == linux ]]; then PLATFORM_RANK=2; else PLATFORM_RANK=0; fi ;;
    all) PLATFORM_RANK=1 ;;
    *) PLATFORM_RANK=0 ;;
  esac
}
PLATFORM_RANK=0

_tool_has_hook() {
  _cfg_load
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_HOOK"
  [[ -n ${!var:-} ]]
}

_tool_is_high() {
  _cfg_load
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_PRIO"
  [[ ${!var:-} == high ]]
}

# True when the tool is used on this platform: it has a hook (the hook
# handles the platforms package: doesn't list), or no package: at all
# (links only), or a package: entry for this platform (~ included).
_tool_is_used_here() {
  _cfg_load
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_GUI"
  if [[ -n ${!var:-} ]] && ! _gui_here; then
    return 1
  fi
  var="CFG_${CFG_ID}_HOOK"
  if [[ -n ${!var:-} ]]; then
    return 0
  fi
  var="CFG_${CFG_ID}_HASPKG"
  if [[ -z ${!var:-} ]]; then
    return 0
  fi
  _cfg_pick "CFG_${CFG_ID}_P"
}

# gui: true in manifest.yml = the tool only works in a graphical session.
# This machine has a graphical interface: macOS and Windows always; Linux
# when a graphical session is running or the system boots into one
# (graphical.target), so an ssh session into a desktop machine counts too.
# Worked out once per run (GUI_HERE).
GUI_HERE=""
_gui_here() {
  if [[ -z $GUI_HERE ]]; then
    GUI_HERE=true
    if [[ $DOTYARD_OS == linux && -z ${WAYLAND_DISPLAY:-}${DISPLAY:-} &&
      ${XDG_SESSION_TYPE:-} != x11 && ${XDG_SESSION_TYPE:-} != wayland ]] &&
      ! { command -v systemctl >/dev/null 2>&1 && [[ $(systemctl get-default 2>/dev/null) == graphical.target ]]; }; then
      GUI_HERE=false
    fi
  fi
  [[ $GUI_HERE == true ]]
}

# Why a tool isn't used here, for status and link.
_not_used_reason() {
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_GUI"
  if [[ -n ${!var:-} ]] && ! _gui_here; then
    echo "gui: true, and this machine has no graphical interface"
  else
    echo "manifest.yml has no package for it here"
  fi
}
