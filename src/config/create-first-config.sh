# Writes the first config.yml from what the machine already used.
#
# It takes the tools and settings from the old dotfiles script's config.yml, or
# from the even older config.yaml in the dotfiles repo. Those files are only
# read. A new machine gets empty lists.

# Set by find_old_config: the old tools and settings as lines of "required",
# "tools" or "setting", a name, and for a setting its value, with tabs between.
OLD_CONFIG_RECORDS=""

# Set by find_old_config: where they come from, for messages. Empty when there
# is no old config.
OLD_CONFIG_ORIGIN=""

# Set by sort_old_config_records.
IMPORTED_REQUIRED_TOOLS=""   # one per line
IMPORTED_OTHER_TOOLS=""      # one per line
IMPORTED_SETTINGS=""         # lines for settings:, such as "  theme: my-theme"

# Prints the records of the old dotfiles script's config.yml. Nothing when the
# file can't be read.
#   $1: the file
read_dotfiles_script_config() {
  yq eval '(.required // [] | .[] | "required\t" + (. | tostring)),
    (.tools // [] | .[] | "tools\t" + (. | tostring)),
    (.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "setting\t" + .key + "\t" + (.value | tostring))' "$1" 2>/dev/null || true
}

# Prints the records of an old config.yaml, which had enabled: (used here) and
# locked: (required) for each tool. Nothing when it can't be read.
#   $1: the text of the file
read_old_config_yaml() {
  yq eval '(.packages // {} | to_entries | .[] | select(.value.enabled == true) |
      ((select(.value.locked == true) | "required\t" + .key), (select(.value.locked != true) | "tools\t" + .key))),
    (.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "setting\t" + .key + "\t" + (.value | tostring))' - <<<"$1" 2>/dev/null || true
}

# Prints the last commit that deleted config.yaml from the dotfiles repo.
# Nothing when there is none.
find_commit_that_deleted_config_yaml() {
  if command -v git >/dev/null 2>&1; then
    git -C "$DOTYARD_REPO" log -1 --diff-filter=D --format=%h -- config/dotfiles/config.yaml 2>/dev/null || true
  fi
}

# Looks for an old config and sets OLD_CONFIG_RECORDS and OLD_CONFIG_ORIGIN.
find_old_config() {
  local dotfiles_script_config="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/config.yml"
  local old_config_yaml="$DOTYARD_REPO/config/dotfiles/config.yaml" old_text deleting_commit
  OLD_CONFIG_RECORDS=""
  OLD_CONFIG_ORIGIN=""

  # First choice: the config of the dotfiles script.
  if [[ -f $dotfiles_script_config ]]; then
    OLD_CONFIG_RECORDS="$(read_dotfiles_script_config "$dotfiles_script_config")"
    OLD_CONFIG_ORIGIN="$(shorten_home_path "$dotfiles_script_config")"
    return 0
  fi

  # Then config.yaml in the repo.
  if [[ -f $old_config_yaml ]]; then
    OLD_CONFIG_RECORDS="$(read_old_config_yaml "$(cat "$old_config_yaml")")"
    OLD_CONFIG_ORIGIN="config/dotfiles/config.yaml"
    return 0
  fi

  # Then the same file from git, from just before it was deleted.
  deleting_commit="$(find_commit_that_deleted_config_yaml)"
  if [[ -n $deleting_commit ]]; then
    old_text="$(git -C "$DOTYARD_REPO" show "$deleting_commit^:config/dotfiles/config.yaml" 2>/dev/null)" || old_text=""
    OLD_CONFIG_RECORDS="$(read_old_config_yaml "$old_text")"
    OLD_CONFIG_ORIGIN="config.yaml from git (before $deleting_commit)"
  fi
}

# Sorts OLD_CONFIG_RECORDS into the three IMPORTED variables.
sort_old_config_records() {
  local record kind name value
  IMPORTED_REQUIRED_TOOLS=""
  IMPORTED_OTHER_TOOLS=""
  IMPORTED_SETTINGS=""
  while IFS= read -r record; do
    [[ -n $record ]] || continue
    IFS=$'\t' read -r kind name value <<<"$record"
    if [[ $kind == setting ]]; then
      # Not log_file: that is the dotfiles script's own log.
      if [[ $name != log_file ]]; then
        IMPORTED_SETTINGS+="  $name: $value"$'\n'
      fi
    elif tool_exists "$name" && tool_is_used_here "$name"; then
      # Tools that are gone or not for this platform are left out.
      if [[ $kind == required ]]; then
        IMPORTED_REQUIRED_TOOLS+="$name"$'\n'
      else
        IMPORTED_OTHER_TOOLS+="$name"$'\n'
      fi
    fi
  done <<<"$OLD_CONFIG_RECORDS"
  # The new config.yml adds the last newline itself.
  IMPORTED_SETTINGS="${IMPORTED_SETTINGS%$'\n'}"
}

# Prints how many tools were found, for messages: "1 required, 4 other tools".
describe_imported_tools() {
  local required_count other_count
  # grep -c prints 0 but fails when there is no line.
  required_count="$(grep -c . <<<"$IMPORTED_REQUIRED_TOOLS" || true)"
  other_count="$(grep -c . <<<"$IMPORTED_OTHER_TOOLS" || true)"
  echo "$required_count required, $other_count other tools"
}

# Makes the imported tools and settings count for this run. A dry run needs
# this, because it has written no file to read them from.
use_imported_config() {
  local settings_line
  MACHINE_CONFIG_LOADED=true
  REQUIRED_TOOL_NAMES="$IMPORTED_REQUIRED_TOOLS"
  OTHER_TOOL_NAMES="$IMPORTED_OTHER_TOOLS"
  while IFS= read -r settings_line; do
    if [[ $settings_line =~ ^\ \ ([A-Za-z0-9_]+):\ (.*)$ ]]; then
      keep_setting "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    fi
  done <<<"$IMPORTED_SETTINGS"
}

# Writes config.yml when there is none yet. After this,
# match_config_to_installed_tools takes off what isn't installed here.
create_first_config() {
  local shown_config_file
  if [[ -z $DOTYARD_REPO || -f $DOTYARD_CONFIG ]]; then
    return 0
  fi
  shown_config_file="$(shorten_home_path "$CONFIG_DIR")/config.yml"
  find_old_config
  sort_old_config_records

  if [[ $DRY_RUN == true ]]; then
    if [[ -n $OLD_CONFIG_ORIGIN ]]; then
      log info "dry run, would write $shown_config_file from $OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
    else
      log info "dry run, would write an empty $shown_config_file (new machine)"
    fi
    use_imported_config
    return 0
  fi

  mkdir -p "$CONFIG_DIR"
  print_new_config "$IMPORTED_SETTINGS" >"$DOTYARD_CONFIG"
  if [[ -n $OLD_CONFIG_ORIGIN ]]; then
    write_config_tool_lists "$IMPORTED_REQUIRED_TOOLS" "$IMPORTED_OTHER_TOOLS" || return 0
    log success "wrote $shown_config_file from $OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
  else
    log success "new machine: wrote $shown_config_file (the installed tools without a hook go in it); pick more with: dotyard (or dotyard link <tool>)"
  fi
  use_imported_config
}
