# Writes the first dotyard.conf from what the machine already used.
#
# It takes the tools and settings from the first of these that is there:
#   ~/.config/dotyard/config.yml    from an older dotyard
#   ~/.config/dotfiles/config.yml   from the old dotfiles script
#   config/dotfiles/config.yaml     in the dotfiles repo, even older. Only the
#                                   names of the tools: a repo doesn't decide which
#                                   settings and required tools a machine has
# Those files are only read, and stay as they are. A new machine gets empty lists.

# Set by find_old_config: where the old tools and settings come from, for
# messages. Empty when there is no old config.
OLD_CONFIG_ORIGIN=""

# true when they come from an older dotyard. Set by find_old_config.
OLD_CONFIG_IS_FROM_DOTYARD=false

# Set by sort_old_config_records. Every line in them ends in a newline.
IMPORTED_REQUIRED_TOOLS=""   # one per line
IMPORTED_OTHER_TOOLS=""      # one per line
IMPORTED_SETTINGS=""         # lines for [[settings]], such as "theme = my-theme"

# Prints a record for each tool that is on (enabled: true) in an old config.yaml
# from the dotfiles repo. Nothing when it can't be read. The settings and the
# required tools (locked: true) in it don't count: a theme can run a script from the
# repo, so only the user may choose one.
#   $1: the text of the file
read_tools_of_old_config_yaml() {
  local tool
  # The word tools comes from here and not from yq: a name with a line break in it
  # can then never become another kind of record.
  while IFS= read -r tool; do
    printf 'tools\t%s\n' "$tool"
  done < <(yq eval '.packages // {} | to_entries | .[] | select(.value.enabled == true) | .key' - <<<"$1" 2>/dev/null)
}

# Prints the last commit that deleted config.yaml from the dotfiles repo.
# Nothing when there is none.
find_commit_that_deleted_config_yaml() {
  if command -v git >/dev/null 2>&1; then
    git -C "$DOTYARD_REPO" log -1 --diff-filter=D --format=%h -- config/dotfiles/config.yaml 2>/dev/null || true
  fi
}

# Prints the config.yml that the first dotyard.conf is made from: an older
# dotyard's, or else the old dotfiles script's. Nothing when neither is there.
print_old_config_yml() {
  local old_config_file
  for old_config_file in "$CONFIG_DIR/config.yml" "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/config.yml"; do
    if [[ -f $old_config_file ]]; then
      printf '%s\n' "$old_config_file"
      return 0
    fi
  done
}

# Looks for an old config and sets OLD_CONFIG_RECORDS (see read-old-config.sh),
# OLD_CONFIG_ORIGIN and OLD_CONFIG_IS_FROM_DOTYARD. Stops the run with exit code
# 1 when there is one that can't be read: with a new dotyard.conf in place, it
# would never be looked at again.
find_old_config() {
  local old_config_yaml="$DOTYARD_REPO/config/dotfiles/config.yaml" old_text deleting_commit
  local old_config_file
  OLD_CONFIG_RECORDS=""
  OLD_CONFIG_ORIGIN=""
  OLD_CONFIG_IS_FROM_DOTYARD=false

  old_config_file="$(print_old_config_yml)"
  if [[ -n $old_config_file ]]; then
    OLD_CONFIG_ORIGIN="$(shorten_home_path "$old_config_file")"
    if [[ ! -r $old_config_file ]]; then
      log error "can't read $OLD_CONFIG_ORIGIN, which has your tools and settings; make it readable, or move it away to start without it"
      exit 1
    fi
    if [[ $old_config_file == "$CONFIG_DIR/config.yml" ]]; then
      OLD_CONFIG_IS_FROM_DOTYARD=true
    fi
    read_old_config_file "$old_config_file"
    return 0
  fi

  # Then config.yaml in the repo.
  if [[ -f $old_config_yaml ]]; then
    OLD_CONFIG_RECORDS="$(read_tools_of_old_config_yaml "$(cat "$old_config_yaml")")"
    OLD_CONFIG_ORIGIN="config/dotfiles/config.yaml"
    return 0
  fi

  # Then the same file from git, from just before it was deleted.
  deleting_commit="$(find_commit_that_deleted_config_yaml)"
  if [[ -n $deleting_commit ]]; then
    old_text="$(git -C "$DOTYARD_REPO" show "$deleting_commit^:config/dotfiles/config.yaml" 2>/dev/null)" || old_text=""
    OLD_CONFIG_RECORDS="$(read_tools_of_old_config_yaml "$old_text")"
    OLD_CONFIG_ORIGIN="config.yaml from git (before $deleting_commit)"
  fi
}

# Sorts OLD_CONFIG_RECORDS into the three IMPORTED variables, and says what it
# leaves out.
sort_old_config_records() {
  local record kind name value tools_left_out=""
  IMPORTED_REQUIRED_TOOLS=""
  IMPORTED_OTHER_TOOLS=""
  IMPORTED_SETTINGS=""
  while IFS= read -r record; do
    [[ -n $record ]] || continue
    IFS=$'\t' read -r kind name value <<<"$record"
    if [[ $kind == setting ]]; then
      import_old_setting "$name" "$value"
    elif ! tool_exists "$name" || ! tool_is_used_here "$name"; then
      # Tools that are gone or not for this platform.
      tools_left_out+=" $name"
    elif [[ $kind == required ]]; then
      IMPORTED_REQUIRED_TOOLS+="$name"$'\n'
    else
      IMPORTED_OTHER_TOOLS+="$name"$'\n'
    fi
  done <<<"$OLD_CONFIG_RECORDS"
  if [[ -n $tools_left_out ]]; then
    log info "$OLD_CONFIG_ORIGIN: left out, not a tool on this machine:$tools_left_out"
  fi
}

# Adds a setting to IMPORTED_SETTINGS, unless dotyard.conf can't have it.
#   $1: the name
#   $2: the value
import_old_setting() {
  local name="$1" value="$2"
  # The dotfiles script's log is its own. Both writing to one file would mix them.
  if [[ $name == log_file && $OLD_CONFIG_IS_FROM_DOTYARD != true ]]; then
    return 0
  fi
  if ! check_conf_value settings "$name" "$value"; then
    log warn "$OLD_CONFIG_ORIGIN: skipped the setting $name: $LINE_MISTAKE"
  elif [[ $'\n'$IMPORTED_SETTINGS == *$'\n'"$name = "* ]]; then
    log warn "$OLD_CONFIG_ORIGIN: skipped the second $name setting"
  else
    IMPORTED_SETTINGS+="$name = $value"$'\n'
  fi
}

# Prints how many tools were found, for messages: "1 required, 4 other tools".
describe_imported_tools() {
  local required_count other_count
  # grep -c prints 0 but fails when there is no line.
  required_count="$(grep -c . <<<"$IMPORTED_REQUIRED_TOOLS" || true)"
  other_count="$(grep -c . <<<"$IMPORTED_OTHER_TOOLS" || true)"
  echo "$required_count required, $other_count other tools"
}

# Makes the imported tools and settings count for this run, also when no file was
# written to read them from.
use_imported_config() {
  local settings_line
  MACHINE_CONFIG_LOADED=true
  REQUIRED_TOOL_NAMES="$IMPORTED_REQUIRED_TOOLS"
  OTHER_TOOL_NAMES="$IMPORTED_OTHER_TOOLS"
  while IFS= read -r settings_line; do
    split_conf_line "$settings_line"
    if [[ $LINE_KIND == value ]]; then
      keep_setting "$LINE_KEY" "$LINE_VALUE"
    fi
  done <<<"$IMPORTED_SETTINGS"
}

# Writes dotyard.conf when there is none yet. Stops the run with exit code 1 when
# the file can't be written, except for doctor.
create_first_config() {
  local shown_config_file old_file_note=""
  # Also when it is a broken link (-L) or a folder: load_machine_config reports
  # those, in a dry run too.
  if [[ -z $DOTYARD_REPO || -e $DOTYARD_CONFIG || -L $DOTYARD_CONFIG ]]; then
    return 0
  fi
  shown_config_file="$(shorten_home_path "$DOTYARD_CONFIG")"
  find_old_config
  sort_old_config_records
  use_imported_config

  if [[ $DRY_RUN == true ]]; then
    if [[ -n $OLD_CONFIG_ORIGIN ]]; then
      log info "dry run, would write $shown_config_file from $OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
    else
      log info "dry run, would write an empty $shown_config_file (new machine)"
    fi
    return 0
  fi

  # It has shown an error when this fails. Without the file it isn't sure which
  # tools are required, so only doctor goes on: it helps to find the problem.
  if ! create_config_file "$IMPORTED_SETTINGS" "$IMPORTED_REQUIRED_TOOLS" "$IMPORTED_OTHER_TOOLS"; then
    if [[ $COMMAND_NAME == doctor ]]; then
      return 0
    fi
    exit 1
  fi
  if [[ $OLD_CONFIG_IS_FROM_DOTYARD == true ]]; then
    old_file_note="; the old file is still there, but dotyard doesn't read it any more"
  fi
  if [[ -n $OLD_CONFIG_ORIGIN ]]; then
    log success "wrote $shown_config_file from $OLD_CONFIG_ORIGIN ($(describe_imported_tools))$old_file_note"
  else
    log success "new machine: wrote $shown_config_file (the installed tools without a hook go in it); pick more with: dotyard (or dotyard link <tool>)"
  fi
}

# Makes sure that the tools and settings of an older version are in dotyard.conf
# before one setting is saved there. Without this, saving would make a nearly
# empty dotyard.conf, and the old file would never be looked at again.
# Exit code: 1, after an error message, when there is an old file that can't be
# taken over yet.
import_old_settings() {
  local old_config_file
  local what_is_needed="the dotfiles repo with your tools; run: dotyard init --path <folder>"
  if [[ -e $DOTYARD_CONFIG || -L $DOTYARD_CONFIG ]]; then
    return 0
  fi
  # This writes the first dotyard.conf when it can read the tools.
  load_settings
  if [[ -f $DOTYARD_CONFIG || $DRY_RUN == true ]]; then
    return 0
  fi
  old_config_file="$(print_old_config_yml)"
  if [[ -z $old_config_file ]]; then
    return 0
  fi
  if [[ -d $DOTYARD_TOOLS ]] && ! command -v yq >/dev/null 2>&1; then
    what_is_needed="yq, which isn't installed; run: dotyard doctor"
  fi
  log error "your older settings in $(shorten_home_path "$old_config_file") have to go into dotyard.conf first, and that needs $what_is_needed"
  return 1
}
