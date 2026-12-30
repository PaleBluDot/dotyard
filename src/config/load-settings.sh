# Reads the config files at the start of a run and applies the settings.
#
# These are the files:
#   config/<tool>                     in the dotfiles repo: the configs of a tool
#   manifests/<tool>.conf             ships with dotyard: the package, links and
#                                     clones of a tool, where the defaults are wrong
#   ~/.config/dotyard/dotyard.conf    what this machine uses: its settings and
#                                     tools, and the user's changes to the manifests
#   ~/.config/dotyard/hooks/          the user's own scripts to install a tool or
#                                     do extra steps for it (optional)

# Added to the name of a file that was in the way of a link, to keep it.
BACKUP_SUFFIX=".bak"

# The theme for machines without Omarchy. Empty: no theme is applied until the
# user picks one, on the setup screen or in dotyard.conf.
THEME=""

# Prints the answer to a question about a YAML file. Uses mikefarah's yq.
#   $1: the question, in yq's language
#   $2: the file
query_yaml() {
  yq eval "$1" "$2"
}

# Says whether there is a config/ folder with tools, and a yq to read config.yml
# with.
settings_can_be_read() {
  [[ -n $DOTYARD_TOOLS && -d $DOTYARD_TOOLS ]] && command -v yq >/dev/null 2>&1
}

# Reads the tools, the hooks and dotyard.conf, and applies the settings. Does
# nothing when they can't be read yet. Not for a command that only prints: this can
# write dotyard.conf and the log file.
#
# Call this directly, not inside $(...). That would be a separate process, and
# everything it read would be lost when that process ends.
load_settings() {
  if ! settings_can_be_read; then
    return 0
  fi
  load_manifest
  # Without the tools, a first dotyard.conf would be written without them too.
  if [[ $MANIFEST_LOADED != true ]]; then
    return 0
  fi
  # Asked once here, so that every $(...) after this has the answer already.
  has_graphical_interface || true
  # status only reads, so it doesn't make a dotyard.conf.
  if [[ $COMMAND_NAME != status ]]; then
    create_first_config
  fi
  load_machine_config
  case "$COMMAND_NAME" in
    # doctor shows the mistakes as failed checks.
    doctor) ;;
    # status changes nothing, so it can go on with the lines that are fine.
    status) warn_about_config_mistakes ;;
    *) stop_at_config_mistakes ;;
  esac

  # A setting that isn't in dotyard.conf keeps its default.
  local value
  value="$(print_setting theme)"
  THEME="${value:-$THEME}"
  value="$(print_setting backup_suffix)"
  BACKUP_SUFFIX="${value:-$BACKUP_SUFFIX}"
  use_log_file_setting
  log debug "settings: backup_suffix=$BACKUP_SUFFIX log_file=${LOG_FILE:-<none>}"
}

# Changes LOG_FILE to the log_file setting, when it is set and can be written.
# Makes the file and its folder when they aren't there, in a dry run too: a dry run
# is logged on purpose, and the log is the only thing it writes.
use_log_file_setting() {
  local wanted_log_file
  expand_home_folder "$(print_setting log_file)"
  wanted_log_file="$FULL_PATH"
  if [[ -z $wanted_log_file || $wanted_log_file == "$LOG_FILE" ]]; then
    return 0
  fi
  if mkdir -p "$(dirname "$wanted_log_file")" 2>/dev/null && touch "$wanted_log_file" 2>/dev/null; then
    log debug "settings.log_file: logging to $wanted_log_file from here on"
    LOG_FILE="$wanted_log_file"
  else
    log warn "settings.log_file: can't write $wanted_log_file; still logging to ${LOG_FILE:-the terminal only}"
  fi
}

# Stops the run with exit code 1 when there is no dotfiles repo with a config/
# folder.
require_config_folder() {
  if [[ -z $DOTYARD_TOOLS || ! -d $DOTYARD_TOOLS ]]; then
    log error "no dotfiles repo with a config/ folder found${DOTYARD_TOOLS:+ at $DOTYARD_REPO}; run: dotyard doctor"
    exit 1
  fi
}

# Stops the run with exit code 1 when the tools can't be read, and says what to
# do. For commands that need them. dotyard.conf may be missing: that is normal on
# a new machine. load_settings has checked it for mistakes.
require_manifest() {
  require_config_folder
  if ! command -v yq >/dev/null 2>&1; then
    log error "yq is not installed; run: dotyard doctor"
    exit 1
  fi
  if [[ $MANIFEST_LOADED != true ]]; then
    # Shows its own error message when they aren't there.
    print_shipped_files_folder >/dev/null || exit 1
    show_shipped_manifest_mistakes
    log error "nothing changed; dotyard's own manifests have mistakes in them. Install dotyard again (see the README)"
    exit 1
  fi
}
