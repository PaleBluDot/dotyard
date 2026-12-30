# Reads and writes config.yml, the file that says what this machine uses.
#
# It holds the tools of this machine, which of them are required, and the
# settings. Other files change config.yml only through the functions here.

#   REQUIRED_TOOL_NAMES    required: names, one per line
#   OTHER_TOOL_NAMES        tools: names, one per line
#   SETTING_<key>   "=value" for a settings: entry
MACHINE_CONFIG_LOADED=false
REQUIRED_TOOL_NAMES=""
OTHER_TOOL_NAMES=""

load_machine_config() {
  if [[ $MACHINE_CONFIG_LOADED == true ]]; then
    return 0
  fi
  MACHINE_CONFIG_LOADED=true
  REQUIRED_TOOL_NAMES=""
  OTHER_TOOL_NAMES=""
  if [[ ! -f $DOTYARD_CONFIG ]] || ! command -v yq >/dev/null 2>&1; then
    return 0
  fi
  local dump line kind a b
  if ! dump="$(query_yaml '(.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "G\t" + .key + "\t" + (.value | tostring)),
    (.required // [] | .[] | "R\t" + (. | tostring)),
    (.tools // [] | .[] | "U\t" + (. | tostring))' "$DOTYARD_CONFIG" 2>/dev/null)"; then
    log warn "$(shorten_home_path "$DOTYARD_CONFIG") can't be read; run: dotyard doctor"
    return 0
  fi
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    line="${line//$'\t'/$FIELD_SEPARATOR}"
    IFS="$FIELD_SEPARATOR" read -r kind a b <<<"$line"
    case "$kind" in
      G)
        # Only names a variable can have (settings keys are plain words).
        if [[ $a =~ ^[A-Za-z0-9_]+$ ]]; then
          printf -v "SETTING_$a" '=%s' "$b"
        fi
        ;;
      R) REQUIRED_TOOL_NAMES+="$a"$'\n' ;;
      U) OTHER_TOOL_NAMES+="$a"$'\n' ;;
    esac
  done <<<"$dump"
}

# A settings: value, or nothing when it isn't set.
print_setting() {
  load_machine_config
  local var="SETTING_$1" value
  value="${!var:-}"
  echo "${value#=}"
}

# required: on this machine (unlink and the interactive screen keep it).
tool_is_required() {
  load_machine_config
  [[ $'\n'$REQUIRED_TOOL_NAMES == *$'\n'"$1"$'\n'* ]]
}

# In config.yml at all (required: or tools:): the tool is used here.
tool_is_in_config() {
  load_machine_config
  [[ $'\n'$REQUIRED_TOOL_NAMES$'\n'$OTHER_TOOL_NAMES == *$'\n'"$1"$'\n'* ]]
}

# "required", "tools" or "-": where config.yml lists the tool.
print_config_list_of_tool() {
  if tool_is_required "$1"; then
    echo required
  elif tool_is_in_config "$1"; then
    echo tools
  else
    echo -
  fi
}

# Every tool in config.yml that is a tool and used on this platform.
list_config_tools() {
  local tool
  while IFS= read -r tool; do
    if tool_is_in_config "$tool" && tool_is_used_here "$tool"; then
      echo "$tool"
    fi
  done < <(list_manifest_tools)
}

# The tools named in the arguments, in run order: priority: high, then
# required here, then the rest; manifest.yml order within each.
sort_tools_in_run_order() {
  local wanted tool pass
  wanted=$'\n'"$(printf '%s\n' "$@")"$'\n'
  for pass in high required rest; do
    while IFS= read -r tool; do
      [[ -n $tool && $wanted == *$'\n'"$tool"$'\n'* ]] || continue
      case "$pass" in
        high) tool_has_high_priority "$tool" || continue ;;
        required) { ! tool_has_high_priority "$tool" && tool_is_required "$tool"; } || continue ;;
        rest) { ! tool_has_high_priority "$tool" && ! tool_is_required "$tool"; } || continue ;;
      esac
      echo "$tool"
    done <<<"$MANIFEST_TOOL_NAMES"
  done
}

# A list as YAML: "key: []", or "key:" with one "  - name" line each.
print_yaml_list() {
  local key="$1" names="$2" name
  if [[ -z ${names//$'\n'/} ]]; then
    echo "$key: []"
    return 0
  fi
  echo "$key:"
  while IFS= read -r name; do
    if [[ -n $name ]]; then
      echo "  - $name"
    fi
  done <<<"$names"
}

# A new config.yml. $1: settings lines ("  theme: starburst"), if any.
print_new_config() {
  cat <<EOF
# This machine's dotfiles setup: never in the repo. dotyard rewrites
# required: and tools: (alphabetical); everything else here, and your own
# edits, are kept. Every run, a tool installed here goes into tools: and
# one removed outside dotyard comes off; one you add by hand stays until
# link installs it.

settings:
${1:-  # theme: starburst}
  # shell: zsh          # this machine's login shell: zsh, bash or fish (asked on the first run)
  # log_file: ~/.local/state/dotyard/dotyard.log
  # backup_suffix: .bak

# Required here: unlink and the interactive screen never remove these
# (unlink --force does, and takes the tool off this list).
required: []

# The other tools used here.
tools: []
EOF
}

# Write required: and tools: (each sorted) into config.yml. Only those two
# blocks change: comments, settings and hand edits stay. A missing file is
# made from the template first.
write_config_tool_lists() {
  local required="$1" used="$2" file="$DOTYARD_CONFIG" tmp
  if [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]; then
    log error "$(shorten_home_path "$CONFIG_DIR") still links into the repo; config.yml must not go in git (run: dotyard doctor)"
    return 1
  fi
  mkdir -p "$CONFIG_DIR"
  if [[ ! -f $file ]]; then
    print_new_config >"$file"
  fi
  tmp="$file.tmp.$$"
  REQ_BLOCK="$(print_yaml_list required "$(printf '%s' "$required" | sort -u)")" \
    TOOLS_BLOCK="$(print_yaml_list tools "$(printf '%s' "$used" | sort -u)")" \
    awk '
      function block(k) { return (k == "required") ? ENVIRON["REQ_BLOCK"] : ENVIRON["TOOLS_BLOCK"] }
      /^(required|tools):/ {
        k = $0; sub(/:.*/, "", k)
        if (!(k in done)) { print block(k); done[k] = 1 }
        skip = 1; next
      }
      skip && /^([ \t]|-)/ { next }
      { skip = 0; print }
      END {
        if (!("required" in done)) { print ""; print block("required") }
        if (!("tools" in done)) { print ""; print block("tools") }
      }
    ' "$file" >"$tmp"
  if ! yq eval '.' "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"
    log error "couldn't update $(shorten_home_path "$file") (it isn't valid YAML afterwards); left it as it was"
    return 1
  fi
  mv "$tmp" "$file"
}

# Put a tool in config.yml: required, tools, or none (taken off both).
#   move_tool_to_config_list <tool> required|tools|none
move_tool_to_config_list() {
  local tool="$1" where="$2" required="" used="" name before
  load_machine_config
  before="$(print_config_list_of_tool "$tool")"
  if [[ $before == "$where" || ( $where == none && $before == - ) ]]; then
    log debug "$tool: config.yml already has it as $before"
    return 0
  fi
  while IFS= read -r name; do
    if [[ -n $name && $name != "$tool" ]]; then
      required+="$name"$'\n'
    fi
  done <<<"$REQUIRED_TOOL_NAMES"
  while IFS= read -r name; do
    if [[ -n $name && $name != "$tool" ]]; then
      used+="$name"$'\n'
    fi
  done <<<"$OTHER_TOOL_NAMES"
  case "$where" in
    required) required+="$tool"$'\n' ;;
    tools) used+="$tool"$'\n' ;;
  esac
  local what
  case "$where" in
    required) what="added to required:" ;;
    tools) what="added to tools:" ;;
    none) what="taken off $before:" ;;
  esac
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, $tool: would be $what in config.yml"
  else
    write_config_tool_lists "$required" "$used" || return 1
    log info "$tool: $what in config.yml"
  fi
  REQUIRED_TOOL_NAMES="$required"
  OTHER_TOOL_NAMES="$used"
}

# Set one settings: entry in config.yml ("  key: value"). Its line, or its
# commented-out "  # key: …" line, is replaced; otherwise it goes first
# under settings:. Everything else in the file stays.
#   save_setting <key> <value>
save_setting() {
  local key="$1" value="$2" file="$DOTYARD_CONFIG" tmp
  if [[ $(print_setting "$key") == "$value" ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would set $key: $value in config.yml"
  else
    mkdir -p "$CONFIG_DIR"
    if [[ ! -f $file ]]; then
      print_new_config >"$file"
    fi
    tmp="$file.tmp.$$"
    # Two passes over the file: the first finds out whether settings: has
    # the key already, the second writes. A comment after the old value
    # ("  # shell: zsh   # …") stays after the new one.
    KEY="$key" VALUE="$value" awk '
      BEGIN { line = "  " ENVIRON["KEY"] ": " ENVIRON["VALUE"]; pat = "^  (# ?)?" ENVIRON["KEY"] ":" }
      FNR == NR {
        if (/^settings:/) s = 1; else if (/^[^ \t#]/) s = 0; else if (s && $0 ~ pat) has = 1
        next
      }
      /^settings:/ { print; s = 1; if (!has) { print line; done = 1 }; next }
      /^[^ \t#]/ { s = 0 }
      s && !done && $0 ~ pat {
        rest = $0; sub(/^  (# ?)?[^:]*:/, "", rest); note = ""
        if (match(rest, /[ \t]+#.*/)) note = substr(rest, RSTART)
        print line note; done = 1; next
      }
      { print }
      END { if (!done) { print ""; print "settings:"; print line } }
    ' "$file" "$file" >"$tmp"
    if ! yq eval '.' "$tmp" >/dev/null 2>&1; then
      rm -f "$tmp"
      log error "couldn't set $key in $(shorten_home_path "$file") (it isn't valid YAML afterwards); left it as it was"
      return 1
    fi
    mv "$tmp" "$file"
    log info "$key: $value in config.yml"
  fi
  printf -v "SETTING_$key" '=%s' "$value"
}
