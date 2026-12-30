# Reads the config files at the start of a run and applies the settings.
#
# There are two config files, and the hooks:
#   config/dotfiles/manifest.yml      in the dotfiles repo: every tool, with its
#                                     package, links and clones
#   config/dotfiles/hooks/<tool>.sh   in the dotfiles repo: extra steps for one
#                                     tool (optional)
#   ~/.config/dotyard/dotyard.conf    what this machine uses: its settings and
#                                     tools

# Added to the name of a file that was in the way of a link, to keep it.
BACKUP_SUFFIX=".bak"

# The theme for machines without Omarchy. Empty: no theme is applied until the
# user picks one, on the setup screen or in dotyard.conf.
THEME=""

# Prints the answer to a question about a YAML file. Uses mikefarah's yq.
#   $1: the question, in yq's language
#   $2: the file. Default: manifest.yml.
query_yaml() {
  yq eval "$1" "${2:-$DOTYARD_TOOLS}"
}

# Says whether there is a manifest.yml and a yq to read it with.
manifest_can_be_read() {
  [[ -n $DOTYARD_TOOLS && -f $DOTYARD_TOOLS ]] && command -v yq >/dev/null 2>&1
}

# Reads manifest.yml, the hooks and dotyard.conf, and applies the settings. Does
# nothing when manifest.yml can't be read yet.
#
# Call this directly, not inside $(...). That would be a separate process, and
# everything it read would be lost when that process ends.
load_settings() {
  if ! manifest_can_be_read; then
    return 0
  fi
  load_manifest
  # Asked once here, so that every $(...) after this has the answer already.
  has_graphical_interface || true
  # help, list and status only read, so they don't make a dotyard.conf.
  case "$COMMAND_NAME" in
    help | list | status) ;;
    *) create_first_config ;;
  esac
  load_machine_config
  case "$COMMAND_NAME" in
    # These don't need the file.
    help | list) ;;
    # doctor shows the mistakes as failed checks.
    doctor) ;;
    # status changes nothing, so it can go on with the lines that are fine.
    status)
      if [[ -n $MACHINE_CONFIG_MISTAKES && ! -f $DOTYARD_CONFIG ]]; then
        # A broken link, or a folder.
        log warn "$MACHINE_CONFIG_MISTAKES; so this doesn't show which tools are in it"
      elif [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
        log warn "dotyard.conf has mistakes in it, so this can be incomplete; run: dotyard doctor"
      fi
      ;;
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

# Stops the run with exit code 1 when the tools can't be read, and says what to
# do. For commands that need them. dotyard.conf may be missing: that is normal on
# a new machine.
require_manifest() {
  if [[ -z $DOTYARD_TOOLS || ! -f $DOTYARD_TOOLS ]]; then
    log error "manifest.yml not found${DOTYARD_TOOLS:+ at $DOTYARD_TOOLS}; run: dotyard doctor"
    exit 1
  fi
  if ! command -v yq >/dev/null 2>&1; then
    log error "yq is not installed; run: dotyard doctor"
    exit 1
  fi
  if [[ $MANIFEST_LOADED != true ]]; then
    log error "manifest.yml can't be read; run: dotyard doctor"
    exit 1
  fi
}
