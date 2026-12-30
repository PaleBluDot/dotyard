# The config command: shows and changes the settings in dotyard.conf.
#
# Only [[settings]]. The tools in that file are changed with link and unlink.

# What is wrong with a setting, for messages. Set by check_setting.
SETTING_MISTAKE=""

# Stops the run with exit code 2 when there is no such setting.
#   $1: the name
check_setting_name() {
  if ! list_has_word "$CONF_SETTINGS" "$1"; then
    log error "unknown setting: $1 (use one of: $CONF_SETTINGS)"
    exit 2
  fi
}

# Stops the run with exit code 2 when an action gets the wrong number of
# arguments.
#   $1: how many it needs
#   $2: how many it got
#   $3: how to use it, for the message
check_argument_count() {
  if [[ $1 -ne $2 ]]; then
    log error "usage: dotyard config $3"
    exit 2
  fi
}

# Sets SETTING_MISTAKE when a theme isn't in the dotfiles repo. Without a repo
# there is nothing to compare it with.
#   $1: the theme
check_theme_setting() {
  local themes
  if ! dotfiles_repo_is_there; then
    return 0
  fi
  themes="$(list_themes)"
  if [[ -z $themes ]]; then
    SETTING_MISTAKE="your dotfiles repo has no themes (config/omarchy/themes)"
  elif ! is_line_in_list "$1" "$themes"; then
    SETTING_MISTAKE="theme must be one of: ${themes//$'\n'/ }"
  fi
}

# Checks a new value for a setting, and sets SETTING_MISTAKE when it is wrong.
#   $1: the name
#   $2: the value
# Exit code: 1 when it is wrong.
check_setting() {
  local name="$1" value="$2"
  SETTING_MISTAKE=""
  if [[ -z $value ]]; then
    SETTING_MISTAKE="$name needs a value. To go back to the default, take its line out of $(shorten_home_path "$DOTYARD_CONFIG")"
    return 1
  fi
  case "$name" in
    theme) check_theme_setting "$value" ;;
    shell)
      if ! list_has_word "$SUPPORTED_SHELLS" "$value"; then
        SETTING_MISTAKE="shell must be one of: $SUPPORTED_SHELLS"
      fi
      ;;
    check_for_updates)
      if ! list_has_word "true false" "$value"; then
        SETTING_MISTAKE="check_for_updates must be true or false"
      fi
      ;;
    backup_suffix)
      # It is added to file names, so a / would name another folder.
      if [[ ! $value =~ ^[A-Za-z0-9._-]+$ ]]; then
        SETTING_MISTAKE="backup_suffix can have only letters, numbers, ., _ and -, such as .bak"
      fi
      ;;
    log_file)
      expand_home_folder "$value"
      if [[ $FULL_PATH != /* || $FULL_PATH == */ || -d $FULL_PATH ]]; then
        SETTING_MISTAKE="log_file must be the full path of a file, such as ~/dotyard.log"
      fi
      ;;
    repo)
      if ! folder_is_dotfiles_repo "$value"; then
        SETTING_MISTAKE="repo must be a git repo with a config/ folder in it, and $value isn't. To make or clone one, run: dotyard init"
      fi
      ;;
  esac
  [[ -z $SETTING_MISTAKE ]]
}

# Prints one setting.
#   $1: the name
# Exit code: 1, with a message, when it isn't set.
print_one_setting() {
  local value
  check_setting_name "$1"
  value="$(print_setting "$1")"
  if [[ -z $value ]]; then
    log error "$1 isn't set"
    exit 1
  fi
  printf '%s\n' "$value"
}

# Prints all settings, as they are written in dotyard.conf. The ones that aren't
# set are comments.
print_all_settings() {
  local name value
  echo "[[settings]]"
  for name in $CONF_SETTINGS; do
    value="$(print_setting "$name")"
    if [[ -n $value ]]; then
      printf '%s = %s\n' "$name" "$value"
    else
      printf '# %s: not set\n' "$name"
    fi
  done
}

# Saves one setting. Every other line in dotyard.conf stays as it is.
#   $1: the name
#   $2: the value
# Exit code: 1 when it can't be saved, 2 for a wrong name or value.
change_setting() {
  local name="$1" value="$2"
  check_setting_name "$name"
  if [[ $name == repo && -n $value ]]; then
    # A relative path would mean another folder in the next run.
    set_full_folder_path "$value"
    value="$FULL_PATH"
  fi
  if ! check_setting "$name" "$value"; then
    log error "$SETTING_MISTAKE"
    exit 2
  fi
  if [[ $name == repo ]]; then
    value="$(shorten_home_path "$value")"
  fi
  stop_at_config_mistakes
  import_old_settings || exit 1
  if [[ $(print_setting "$name") == "$value" ]]; then
    log unchanged "$name is already $value"
    return 0
  fi
  save_setting "$name" "$value" || exit 1
  if [[ $name == repo && -n $REPO_FROM_ENVIRONMENT ]]; then
    log warn "DOTYARD_REPO is set to $REPO_FROM_ENVIRONMENT, and that comes first"
  fi
}

# Runs dotyard config.
#   $1: get, set, print or path
#   $2: the setting, for get and set
#   $3: the new value, for set
# Exit code: 1 when a setting isn't set or can't be saved, 2 for wrong arguments.
cmd_config() {
  local action="${1:-}"
  if [[ $# -gt 0 ]]; then
    shift
  fi
  case "$action" in
    get)
      check_argument_count 1 $# "get <key>"
      warn_about_incomplete_settings
      print_one_setting "$1"
      ;;
    set)
      check_argument_count 2 $# "set <key> <value>"
      change_setting "$1" "$2"
      ;;
    print)
      check_argument_count 0 $# "print"
      warn_about_incomplete_settings
      print_all_settings
      ;;
    path)
      check_argument_count 0 $# "path"
      printf '%s\n' "$DOTYARD_CONFIG"
      ;;
    *)
      log error "usage: dotyard config get <key> | set <key> <value> | print | path"
      exit 2
      ;;
  esac
}

# Warns when dotyard.conf has a mistake in it: a setting on a wrong line doesn't
# count, so what is printed can be incomplete.
warn_about_incomplete_settings() {
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    log warn "dotyard.conf has mistakes in it, so this can be incomplete; run: dotyard doctor"
  fi
}
