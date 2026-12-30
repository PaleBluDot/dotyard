# Writes config.yml, the file that says what this machine uses.
#
# Only the lines that have to change are changed: comments, the other settings
# and the user's own edits stay. Other files change config.yml only through the
# functions here.

# Prints a list of tools as YAML: "tools: []", or "tools:" with a line "  - git"
# for each name.
#   $1: the name of the list: required or tools
#   $2: the tools, one per line
print_yaml_list() {
  local list_name="$1" tools="$2" tool
  if [[ -z ${tools//$'\n'/} ]]; then
    echo "$list_name: []"
    return 0
  fi
  echo "$list_name:"
  while IFS= read -r tool; do
    if [[ -n $tool ]]; then
      echo "  - $tool"
    fi
  done <<<"$tools"
}

# Prints a new config.yml with empty lists.
#   $1: lines for settings:, such as "  theme: my-theme". Optional.
print_new_config() {
  cat <<EOF
# This machine's dotfiles setup: never in the repo. dotyard rewrites
# required: and tools: (alphabetical); everything else here, and your own
# edits, are kept. link, unlink, doctor and the setup screen also put a tool
# installed here into tools: and take off one removed outside dotyard. A tool
# with a hook only goes in when you pick it, as in: dotyard link bash. One
# you add by hand stays until link installs it.

settings:
${1:-  # theme: my-theme   # a folder in config/omarchy/themes; no theme without it}
  # shell: zsh          # this machine's login shell: zsh, bash or fish (asked on the first run)
  # log_file: ~/.local/state/dotyard/dotyard.log
  # backup_suffix: .bak
  # check_for_updates: false   # don't say when there is a new dotyard

# Required here: unlink and the interactive screen never remove these
# (unlink --force does, and takes the tool off this list).
required: []

# The other tools used here.
tools: []
EOF
}

# Makes config.yml with empty lists when there is none yet.
create_config_file() {
  mkdir -p "$CONFIG_DIR"
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    print_new_config >"$DOTYARD_CONFIG"
  fi
}

# Puts a new version of config.yml in place, but only when it is valid YAML.
#   $1: the file with the new version. It is gone afterwards.
#   $2: what was being done, for the error: "update <file>"
# Exit code: 1 when it isn't valid. config.yml is then left as it was.
replace_config_file() {
  local new_config_file="$1" action="$2"
  if ! yq eval '.' "$new_config_file" >/dev/null 2>&1; then
    rm -f "$new_config_file"
    log error "couldn't $action (it isn't valid YAML afterwards); left it as it was"
    return 1
  fi
  mv "$new_config_file" "$DOTYARD_CONFIG"
}

# Writes both lists of tools into config.yml, each in alphabetical order.
#   $1: the tools for required:, one per line
#   $2: the tools for tools:, one per line
# Exit code: 1 when config.yml wasn't changed.
write_config_tool_lists() {
  local required_tools="$1" other_tools="$2" new_config_file="$DOTYARD_CONFIG.tmp.$$"
  # The old dotfiles script had its config in the repo, with a link to it. This
  # file must never end up there.
  if [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]; then
    log error "$(shorten_home_path "$CONFIG_DIR") still links into the repo; config.yml must not go in git (run: dotyard doctor)"
    return 1
  fi
  create_config_file

  # awk copies the file and puts the new lists where the old ones were, or at
  # the end when the file has none. The lists go through the environment because
  # awk's own variables can't have a newline on every system.
  REQUIRED_LIST="$(print_yaml_list required "$(printf '%s' "$required_tools" | sort -u)")" \
    TOOLS_LIST="$(print_yaml_list tools "$(printf '%s' "$other_tools" | sort -u)")" \
    awk '
      function new_list(name) {
        return (name == "required") ? ENVIRON["REQUIRED_LIST"] : ENVIRON["TOOLS_LIST"]
      }
      # The first line of a list: print the new list instead.
      /^(required|tools):/ {
        name = $0
        sub(/:.*/, "", name)
        if (!(name in printed)) { print new_list(name); printed[name] = 1 }
        in_old_list = 1
        next
      }
      # The other lines of the old list start with a space, a tab or a dash.
      in_old_list && /^([ \t]|-)/ { next }
      { in_old_list = 0; print }
      END {
        if (!("required" in printed)) { print ""; print new_list("required") }
        if (!("tools" in printed)) { print ""; print new_list("tools") }
      }
    ' "$DOTYARD_CONFIG" >"$new_config_file"
  replace_config_file "$new_config_file" "update $(shorten_home_path "$DOTYARD_CONFIG")"
}

# Prints a list without one of its lines. Every line ends in a newline.
#   $1: the text to leave out
#   $2: the list, one per line
print_list_without() {
  local line
  while IFS= read -r line; do
    if [[ -n $line && $line != "$1" ]]; then
      printf '%s\n' "$line"
    fi
  done <<<"$2"
}

# Puts a tool in one of the lists of config.yml and takes it off the other one.
#   $1: the tool
#   $2: required, tools, or none to take it off both
# Exit code: 1 when config.yml couldn't be written.
move_tool_to_config_list() {
  local tool="$1" new_list="$2" old_list required_tools other_tools change
  load_machine_config
  old_list="$(print_config_list_of_tool "$tool")"
  if [[ $old_list == "$new_list" || ($new_list == none && $old_list == -) ]]; then
    log debug "$tool: config.yml already has it as $old_list"
    return 0
  fi

  required_tools="$(print_list_without "$tool" "$REQUIRED_TOOL_NAMES")"$'\n'
  other_tools="$(print_list_without "$tool" "$OTHER_TOOL_NAMES")"$'\n'
  case "$new_list" in
    required)
      required_tools+="$tool"$'\n'
      change="added to required:"
      ;;
    tools)
      other_tools+="$tool"$'\n'
      change="added to tools:"
      ;;
    none) change="taken off $old_list:" ;;
  esac

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, $tool: would be $change in config.yml"
  else
    write_config_tool_lists "$required_tools" "$other_tools" || return 1
    log info "$tool: $change in config.yml"
  fi
  # A dry run remembers it too, so that what follows is shown as it would be.
  REQUIRED_TOOL_NAMES="$required_tools"
  OTHER_TOOL_NAMES="$other_tools"
}

# Saves one setting in config.yml. It replaces the setting's own line, or the
# example line that is commented out ("  # shell: zsh"). Without such a line it
# becomes the first one under settings:.
#   $1: the name
#   $2: the value
# Exit code: 1 when config.yml couldn't be written.
save_setting() {
  local name="$1" value="$2" new_config_file="$DOTYARD_CONFIG.tmp.$$"
  if [[ $(print_setting "$name") == "$value" ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would set $name: $value in config.yml"
    keep_setting "$name" "$value"
    return 0
  fi
  create_config_file

  # awk gets the file twice. The first time it only finds out whether settings:
  # has a line for this name. The second time it writes the new version. A
  # comment after the old value stays after the new one.
  SETTING_NAME="$name" SETTING_VALUE="$value" awk '
    BEGIN {
      new_line = "  " ENVIRON["SETTING_NAME"] ": " ENVIRON["SETTING_VALUE"]
      old_line_pattern = "^  (# ?)?" ENVIRON["SETTING_NAME"] ":"
    }
    # The first time. FNR counts the lines of this file, NR of both together.
    FNR == NR {
      if (/^settings:/) in_settings = 1
      else if (/^[^ \t#]/) in_settings = 0
      else if (in_settings && $0 ~ old_line_pattern) has_old_line = 1
      next
    }
    # The second time.
    /^settings:/ {
      print
      in_settings = 1
      if (!has_old_line) { print new_line; is_written = 1 }
      next
    }
    /^[^ \t#]/ { in_settings = 0 }
    in_settings && !is_written && $0 ~ old_line_pattern {
      old_value = $0
      sub(/^  (# ?)?[^:]*:/, "", old_value)
      comment = ""
      if (match(old_value, /[ \t]+#.*/)) comment = substr(old_value, RSTART)
      print new_line comment
      is_written = 1
      next
    }
    { print }
    END { if (!is_written) { print ""; print "settings:"; print new_line } }
  ' "$DOTYARD_CONFIG" "$DOTYARD_CONFIG" >"$new_config_file"
  replace_config_file "$new_config_file" "set $name in $(shorten_home_path "$DOTYARD_CONFIG")" || return 1
  log info "$name: $value in config.yml"
  keep_setting "$name" "$value"
}
