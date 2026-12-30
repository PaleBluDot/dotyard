# Asks for the sudo password once, before the work starts.
#
# Only when one of the tools has system files that would change. Never in a
# dry run.

# "true" when linking (link) or unlinking (unlink) a tool would change a
# system file: for link, a copy is missing or differs, or its unit isn't
# enabled yet; for unlink, a copy is there to remove.
_system_needs_root() {
  local tool="$1" mode="$2" src dest state
  while IFS=$'\t' read -r src dest; do
    _link_flags_get "$src" "$dest"
    if [[ $LINK_COPY != true ]]; then
      continue
    fi
    state="$(_copy_state "$(_src_path "$src")" "$dest")"
    if [[ $mode == unlink ]]; then
      if [[ $state != missing ]]; then
        echo true
        return 0
      fi
    elif [[ $state != copied ]]; then
      echo true
      return 0
    elif [[ $LINK_ENABLE == true ]] &&
      command -v systemctl >/dev/null 2>&1 &&
      ! systemctl is-enabled --quiet "$(basename "$dest")" 2>/dev/null; then
      echo true
      return 0
    fi
  done < <(tool_links "$tool")
  echo false
}

# Tools with system files (a dest outside $HOME) need root for them. Before
# changing anything, ask for the sudo password (sudo -v); refused = stop,
# nothing changed. Later sudo calls in this run don't ask again. A dry run
# changes nothing, so it doesn't ask.
# Only tools whose system files would actually change count: a link run
# where every copy is already in place (and its unit enabled) doesn't ask,
# so a repeat link or update with nothing to change doesn't prompt for one.
#   _require_sudo link|unlink <tool...>
_require_sudo() {
  local mode="$1" tool need=""
  shift
  if [[ $DRY_RUN == true || $EUID -eq 0 ]]; then
    return 0
  fi
  for tool in "$@"; do
    if [[ $(_system_needs_root "$tool" "$mode") == true ]]; then
      need="${need:+$need, }$tool"
    fi
  done
  if [[ -z $need ]]; then
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    log error "$need installs system files and needs root, but sudo isn't installed; nothing changed"
    exit 1
  fi
  # Shown even when QUIET: it explains the password prompt that follows.
  local why="system files to install or update"
  if [[ $mode == unlink ]]; then
    why="system files to remove"
  fi
  printf '%s\n' "$need: $why; sudo needs your password" >&2
  _log_to_file "INFO" "$need: $why; sudo needs your password"
  if ! sudo -v; then
    log error "$need installs system files and sudo was refused; nothing changed"
    exit 1
  fi
}
