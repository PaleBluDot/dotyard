# Reads config.yml, the file that says what this machine uses.
#
# It holds the tools of this machine, which of them are required, and the
# settings. write-machine-config.sh changes the file.
#
# A setting is kept in a variable SETTING_<name>, with an = sign in front of the
# value to tell an empty value from none.

# true once config.yml has been read, or when there is nothing to read.
MACHINE_CONFIG_LOADED=false

# The names in the two lists of config.yml, one per line, each ending in a
# newline. REQUIRED_TOOL_NAMES is required:, OTHER_TOOL_NAMES is tools:.
REQUIRED_TOOL_NAMES=""
OTHER_TOOL_NAMES=""

# Reads config.yml, if that wasn't done yet. A file that isn't there is the same
# as an empty one. Warns when the file can't be read.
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

  # One line for each setting and each tool, with tabs between the fields.
  local records record kind name value
  if ! records="$(query_yaml '(.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "setting\t" + .key + "\t" + (.value | tostring)),
    (.required // [] | .[] | "required\t" + (. | tostring)),
    (.tools // [] | .[] | "tools\t" + (. | tostring))' "$DOTYARD_CONFIG" 2>/dev/null)"; then
    log warn "$(shorten_home_path "$DOTYARD_CONFIG") can't be read; run: dotyard doctor"
    return 0
  fi

  while IFS= read -r record; do
    [[ -n $record ]] || continue
    record="${record//$'\t'/$FIELD_SEPARATOR}"
    IFS="$FIELD_SEPARATOR" read -r kind name value <<<"$record"
    case "$kind" in
      setting) keep_setting "$name" "$value" ;;
      required) REQUIRED_TOOL_NAMES+="$name"$'\n' ;;
      tools) OTHER_TOOL_NAMES+="$name"$'\n' ;;
    esac
  done <<<"$records"
}

# Keeps a setting for the rest of this run. A name that can't be part of a
# variable name is no setting of dotyard, so it is left out.
#   $1: the name
#   $2: the value
keep_setting() {
  if [[ $1 =~ ^[A-Za-z0-9_]+$ ]]; then
    printf -v "SETTING_$1" '=%s' "$2"
  fi
}

# Prints the value of a setting. Nothing when it isn't set.
#   $1: the name
print_setting() {
  load_machine_config
  local variable_name="SETTING_$1" value
  value="${!variable_name:-}"
  echo "${value#=}"
}

# Says whether a tool is required on this machine. Those are never removed
# without --force.
#   $1: the tool
tool_is_required() {
  load_machine_config
  is_line_in_list "$1" "$REQUIRED_TOOL_NAMES"
}

# Says whether a tool is in one of the two lists of config.yml.
#   $1: the tool
tool_is_in_config() {
  load_machine_config
  is_line_in_list "$1" "$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
}

# Prints the list of config.yml a tool is in: required, tools, or - for none.
#   $1: the tool
print_config_list_of_tool() {
  if tool_is_required "$1"; then
    echo required
  elif tool_is_in_config "$1"; then
    echo tools
  else
    echo -
  fi
}

# Prints the tools in config.yml that exist and are used on this platform, one
# per line, in the order of manifest.yml.
list_config_tools() {
  local tool
  while IFS= read -r tool; do
    if tool_is_in_config "$tool" && tool_is_used_here "$tool"; then
      echo "$tool"
    fi
  done < <(list_manifest_tools)
}

# Prints the group a tool belongs to. The groups are handled in this order:
# high (priority: high), required (on this machine), and rest.
#   $1: the tool
print_run_order_group() {
  if tool_has_high_priority "$1"; then
    echo high
  elif tool_is_required "$1"; then
    echo required
  else
    echo rest
  fi
}

# Prints tools in the order they are handled, one per line. Within a group they
# keep the order of manifest.yml.
#   $@: the tools
sort_tools_in_run_order() {
  local wanted_tools tool group
  wanted_tools="$(printf '%s\n' "$@")"
  for group in high required rest; do
    while IFS= read -r tool; do
      if is_line_in_list "$tool" "$wanted_tools" && [[ $(print_run_order_group "$tool") == "$group" ]]; then
        echo "$tool"
      fi
    done <<<"$MANIFEST_TOOL_NAMES"
  done
}
