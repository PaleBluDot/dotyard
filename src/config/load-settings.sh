# Reads the config files at the start of a run and applies the settings.
#
# These are the files:
#   config/<tool>                     in the dotfiles repo: the configs of a tool
#   config/dotfiles/hooks/<tool>.sh   in the dotfiles repo: extra steps for one
#                                     tool (optional)
#   manifests/<tool>.conf             ships with dotyard: the package, links and
#                                     clones of a tool, where the defaults are wrong
#   ~/.config/dotyard/dotyard.conf    the user's changes to those (optional)
#   ~/.config/dotyard/config.yml      what this machine uses: its settings and
#                                     tools

# Added to the name of a file that was in the way of a link, to keep it.
BACKUP_SUFFIX=".bak"

# The theme for machines without Omarchy. Empty: no theme is applied until the
# user picks one, on the setup screen or in config.yml.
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

# Reads the tools, the hooks and config.yml, and applies the settings. Does
# nothing when they can't be read yet.
#
# Call this directly, not inside $(...). That would be a separate process, and
# everything it read would be lost when that process ends.
load_settings() {
  if ! settings_can_be_read; then
    return 0
  fi
  # help also works without the manifests, for a dotyard file on its own.
  if [[ $COMMAND_NAME != help ]]; then
    load_manifest
    # Without the tools, a first config.yml would be written without them too.
    if [[ $MANIFEST_LOADED != true ]]; then
      return 0
    fi
  fi
  # Asked once here, so that every $(...) after this has the answer already.
  has_graphical_interface || true
  # A command that only prints doesn't make a config.yml, and status doesn't
  # either: it only reads, but it does write a log.
  if ! command_only_prints "$COMMAND_NAME" && [[ $COMMAND_NAME != status ]]; then
    create_first_config
  fi
  load_machine_config

  # A setting that isn't in config.yml keeps its default.
  local value
  value="$(print_setting theme)"
  THEME="${value:-$THEME}"
  value="$(print_setting backup_suffix)"
  BACKUP_SUFFIX="${value:-$BACKUP_SUFFIX}"
  # That makes the log file, so not for a command that only prints either.
  if ! command_only_prints "$COMMAND_NAME"; then
    use_log_file_setting
  fi
  log debug "settings: backup_suffix=$BACKUP_SUFFIX log_file=${LOG_FILE:-<none>}"
}

# Changes LOG_FILE to the log_file setting, when it is set and can be written.
use_log_file_setting() {
  local wanted_log_file
  wanted_log_file="$(print_setting log_file)"
  # In YAML a ~ is just a character. Turn one at the start into the home folder.
  wanted_log_file="${wanted_log_file/#\~/$HOME}"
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

# Stops the run with exit code 1 when the tools can't be read, and says what to
# do. For commands that need them. config.yml may be missing: that is normal on
# a new machine.
require_manifest() {
  if [[ -z $DOTYARD_TOOLS || ! -d $DOTYARD_TOOLS ]]; then
    log error "no dotfiles repo with a config/ folder found${DOTYARD_TOOLS:+ at $DOTYARD_REPO}; run: dotyard doctor"
    exit 1
  fi
  if ! command -v yq >/dev/null 2>&1; then
    log error "yq is not installed; run: dotyard doctor"
    exit 1
  fi
  if [[ $MANIFEST_LOADED != true ]]; then
    # Shows its own error message when they aren't there.
    print_shipped_files_folder >/dev/null || exit 1
    show_dotyard_conf_mistakes
    log error "$(shorten_home_path "$DOTYARD_CONF_FILE") has mistakes in it; correct the lines above first. Nothing changed"
    exit 1
  fi
}

# Shows every mistake in the user's dotyard.conf.
show_dotyard_conf_mistakes() {
  local mistake
  while IFS= read -r mistake; do
    if [[ -n $mistake ]]; then
      log error "$mistake"
    fi
  done < <(list_dotyard_conf_mistakes)
}

# Prints the mistakes in the user's dotyard.conf, one per line. Nothing without
# that file.
list_dotyard_conf_mistakes() {
  if [[ -f $DOTYARD_CONF_FILE ]]; then
    # Prints only standard error: that is where the mistakes are.
    { read_conf_file "$DOTYARD_CONF_FILE" settings >/dev/null; } 2>&1 || true
  fi
}
