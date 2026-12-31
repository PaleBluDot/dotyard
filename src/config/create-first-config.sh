# Writes the first dotyard.conf from what the machine already used.
#
# It takes the tools and settings from the first of these that is there:
#   ~/.config/dotyard/config.yml    from an older dotyard
#   ~/.config/dotfiles/config.yml   from the old dotfiles script
# Never from the dotfiles repo: that can be somebody else's, and only the user
# decides what a machine installs and which settings it has.
# Those files are only read, and stay as they are. A new machine gets empty lists.
#
# A tool in them that has no config in the dotfiles repo counts too, when dotyard has
# a manifest for it: it is only a package then. Any other name is left out.

# Set by find_old_config: where the old tools and settings come from, for
# messages. Empty when there is no old config.
OLD_CONFIG_ORIGIN=""

# true when they come from an older dotyard. Set by find_old_config.
OLD_CONFIG_IS_FROM_DOTYARD=false

# Set by sort_old_config_records. Every line in them ends in a newline.
IMPORTED_REQUIRED_TOOLS=""   # one per line
IMPORTED_OTHER_TOOLS=""      # one per line
IMPORTED_SETTINGS=""         # lines for [[settings]], such as "shell = zsh"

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
  fi
}

# Says whether the first dotyard.conf still has to be made. Not when there is a broken
# link (-L) or a folder in its place: load_machine_config reports those, in a dry run too.
first_config_is_missing() {
  [[ -n $DOTYARD_REPO && ! -e $DOTYARD_CONFIG && ! -L $DOTYARD_CONFIG ]]
}

# Looks for an old config, and makes its tools that have a manifest known for this run,
# also the ones without a config in the dotfiles repo. Those are normally only tools once
# they are in dotyard.conf, which isn't there yet. So this adds their names to what was
# read from dotyard.conf, as if they were in it. Does nothing when there is a dotyard.conf.
#
# load_settings calls this before load_manifest, which takes the names from there. So
# nothing here may call tool_exists: that would read the tools without these names.
# Sets: the same as find_old_config.
find_tools_of_old_config() {
  local kind name shipped_files_folder
  if ! first_config_is_missing; then
    return 0
  fi
  # Without dotyard's own files load_manifest reads nothing, and the command stops.
  shipped_files_folder="$(print_shipped_files_folder 2>/dev/null)" || return 0
  # First, because this empties MACHINE_CONFIG_LINES when it wasn't done yet.
  load_machine_config
  find_old_config
  while IFS=$'\t' read -r kind name _; do
    # The name is checked before it becomes part of a path.
    if [[ $kind == setting ]] || ! name_can_be_a_tool "$name" ||
      [[ ! -f $shipped_files_folder/manifests/$name.conf ]]; then
      continue
    fi
    # The fields of read_conf_file: line number, tool, section, platform, key and
    # value. The number is 0, because there is no such line.
    MACHINE_CONFIG_LINES+="0$CONF_SEPARATOR$CONF_SEPARATOR$kind$CONF_SEPARATOR$CONF_SEPARATOR$name$CONF_SEPARATOR"$'\n'
  done <<<"$OLD_CONFIG_RECORDS"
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
      # Names that dotyard doesn't know, and tools that are archived or not for this
      # platform.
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
  if [[ $name == theme ]]; then
    log info "$OLD_CONFIG_ORIGIN: left out the theme setting: dotyard doesn't do themes any more"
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
  # The fonts that dotyard installed before belong here too. create_config_file writes them.
  WANTED_NERD_FONTS="$(join_remembered_fonts)"
  while IFS= read -r settings_line; do
    split_conf_line "$settings_line"
    if [[ $LINE_KIND == value ]]; then
      keep_setting "$LINE_KEY" "$LINE_VALUE"
    fi
  done <<<"$IMPORTED_SETTINGS"
}

# Makes the first dotyard.conf when there is none yet: uses the old config that
# find_tools_of_old_config found for this run, and writes the file. The setup screen
# writes it later, after a yes.
create_first_config() {
  local shown_config_file
  if ! first_config_is_missing; then
    return 0
  fi
  shown_config_file="$(shorten_home_path "$DOTYARD_CONFIG")"
  sort_old_config_records
  use_imported_config

  if [[ $SETUP_WAITS_FOR_YES == true ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    if [[ -n $OLD_CONFIG_ORIGIN ]]; then
      log info "dry run, would write $shown_config_file from $OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
    else
      log info "dry run, would write an empty $shown_config_file (new machine)"
    fi
    return 0
  fi
  write_first_config
}

# Writes the first dotyard.conf, with what sort_old_config_records found. Stops the
# run with exit code 1 when the file can't be written, except for doctor.
write_first_config() {
  local shown_config_file old_file_note=""
  shown_config_file="$(shorten_home_path "$DOTYARD_CONFIG")"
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
# taken over yet. The same in a dry run, which only leaves out the writing.
import_old_settings() {
  local old_config_file
  if [[ -e $DOTYARD_CONFIG || -L $DOTYARD_CONFIG ]]; then
    return 0
  fi
  # This writes the first dotyard.conf when it can read the tools. A dry run only says so.
  load_settings
  if [[ -f $DOTYARD_CONFIG || ($DRY_RUN == true && $MANIFEST_LOADED == true) ]]; then
    return 0
  fi
  old_config_file="$(print_old_config_yml)"
  if [[ -z $old_config_file ]]; then
    return 0
  fi
  # Another folder for the repo doesn't help with the next two. The first shows its own
  # error message.
  print_shipped_files_folder >/dev/null || return 1
  if [[ -n $SHIPPED_MANIFEST_MISTAKES ]]; then
    show_shipped_manifest_mistakes
    log error "your older settings in $(shorten_home_path "$old_config_file") have to go into dotyard.conf first, but dotyard's own manifests have mistakes in them; install dotyard again (see the README)"
    return 1
  fi
  # init makes or clones the repo first, and a dry run doesn't. So it isn't there yet.
  if [[ $DRY_RUN == true && $COMMAND_NAME == init && ! -e $DOTYARD_REPO/.git ]]; then
    return 0
  fi
  log error "your older settings in $(shorten_home_path "$old_config_file") have to go into dotyard.conf first, and that needs the dotfiles repo with your tools; run: dotyard init --path <folder>"
  return 1
}
