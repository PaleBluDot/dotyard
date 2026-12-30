# Reads the config files at the start of a run and applies the settings.
#
# load_settings reads manifest.yml and config.yml, then sets the theme, the
# backup suffix and the log file. _require_config stops commands that can't
# work without a readable manifest.yml.

# ════════════════════════════════════════════════════════════════════════
# CONFIG FILES (#51)
#   config/dotfiles/manifest.yml      every tool: package, links, clones (repo)
#   config/dotfiles/hooks/<tool>.sh   extra steps for a tool (repo, optional)
#   ~/.config/dotyard/config.yml      this machine: settings, required, tools
# ════════════════════════════════════════════════════════════════════════

BACKUP_SUFFIX=".bak"
THEME="starburst"   # settings.theme: the theme machines without Omarchy use

# Run one yq query against a file (default: manifest.yml).
_yq() {
  yq eval "$1" "${2:-$DOTYARD_TOOLS}"
}

# Read both files, once they can be read: manifest.yml (and the hooks),
# then this machine's config.yml (written from the old config.yaml on the
# first run after #51), then its settings. Unset = built-in default.
# Runs in the main shell: a first read inside $(…) or < <(…) would be lost
# with the subshell.
load_settings() {
  if [[ -z $DOTYARD_TOOLS || ! -f $DOTYARD_TOOLS ]] || ! command -v yq >/dev/null 2>&1; then
    return 0
  fi
  _cfg_load
  # In the main shell, so every $(…) after it has the answer.
  _gui_here || true
  case "$LOG_CMD" in
    help | list) ;;
    *) _config_migrate ;;
  esac
  _machine_load
  local value
  value="$(_cfg_setting theme)"
  THEME="${value:-$THEME}"
  value="$(_cfg_setting backup_suffix)"
  if [[ -n $value ]]; then
    BACKUP_SUFFIX="$value"
  fi
  value="$(_cfg_setting log_file)"
  # "~" in YAML is plain text; ${value/#\~/$HOME} turns a leading ~ into $HOME.
  value="${value/#\~/$HOME}"
  if [[ -n $value && $value != "$LOG_FILE" ]]; then
    if mkdir -p "$(dirname "$value")" 2>/dev/null && touch "$value" 2>/dev/null; then
      log debug "settings.log_file: logging to $value from here on"
      LOG_FILE="$value"
    else
      log warn "settings.log_file: can't write $value; still logging to ${LOG_FILE:-the terminal only}"
    fi
  fi
  log debug "settings: backup_suffix=$BACKUP_SUFFIX log_file=${LOG_FILE:-<none>}"
}

# Commands that read the tools need manifest.yml and yq. config.yml may
# be missing (a new machine): it's written by the first link.
_require_config() {
  if [[ -z $DOTYARD_TOOLS || ! -f $DOTYARD_TOOLS ]]; then
    log error "manifest.yml not found${DOTYARD_TOOLS:+ at $DOTYARD_TOOLS}; run: dotyard doctor"
    exit 1
  fi
  if ! command -v yq >/dev/null 2>&1; then
    log error "yq is not installed; run: dotyard doctor"
    exit 1
  fi
  if [[ $CFG_LOADED != true ]]; then
    log error "manifest.yml can't be read; run: dotyard doctor"
    exit 1
  fi
}
