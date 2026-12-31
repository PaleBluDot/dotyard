# Asks for the sudo password once, before the work starts.
#
# Only when one of the tools has system files (files outside the home folder)
# that would change. Never in a dry run.

# Says whether linking or unlinking a tool would change a system file.
#   $1: the tool
#   $2: link or unlink
system_files_would_change() {
  local tool="$1" action="$2" source destination state
  while IFS=$'\t' read -r source destination; do
    set_link_kind "$source" "$destination"
    if [[ $LINK_IS_COPY != true ]]; then
      continue
    fi
    state="$(print_system_file_state "$(config_source_path "$source")" "$destination")"
    if [[ $action == unlink ]]; then
      # There is something to remove, or a backup to put back.
      if [[ $state != missing || -e $SYSTEM_BACKUP_DIR$destination ]]; then
        return 0
      fi
    elif [[ $state != copied ]]; then
      # The copy is missing or differs.
      return 0
    elif [[ $LINK_IS_SYSTEMD_UNIT == true ]] &&
      command -v systemctl >/dev/null 2>&1 &&
      ! systemctl is-enabled --quiet "$(basename "$destination")" 2>/dev/null; then
      # The copy is right, but the systemd unit isn't turned on yet.
      return 0
    fi
  done < <(list_tool_links "$tool")
  return 1
}

# Says why sudo is needed and asks for the password, so that later sudo calls don't
# ask again. Says and asks nothing when sudo needs no password now. Never call it in
# a dry run.
#   $1: why
# Exit code: not 0 when sudo is refused. Ctrl-C stops the run.
ask_sudo_password_because() {
  # -n: fail instead of asking. "sudo -v" can ask for a password that the commands
  # themselves don't need: a user can be allowed to run everything without one, and
  # also be in a group that needs one.
  # </dev/null: otherwise sudo can swallow what the user typed for the next question.
  if sudo -n true </dev/null >/dev/null 2>&1; then
    return 0
  fi
  # Not through log: this explains the password question that follows, so it
  # has to show on the quiet screens too.
  printf '%s\n' "$1; sudo needs your password" >&2
  write_to_log_file "INFO" "$1; sudo needs your password"
  # Through run_cmd, so that Ctrl-C at the question stops the run. sudo asks on the
  # terminal itself.
  run_cmd sudo -v
}

# Asks for the sudo password when it will be needed, so that later sudo calls
# don't ask again. Stops the run with exit code 1 when sudo isn't there or is
# refused, before anything is changed.
#   $1: link or unlink
#   $2 and on: the tools
ask_sudo_password() {
  local action="$1" tool tools_with_changes="" reason
  shift
  if [[ $DRY_RUN == true || $EUID -eq 0 ]]; then
    return 0
  fi
  for tool in "$@"; do
    if system_files_would_change "$tool" "$action"; then
      tools_with_changes="${tools_with_changes:+$tools_with_changes, }$tool"
    fi
  done
  if [[ -z $tools_with_changes ]]; then
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    log error "$tools_with_changes installs system files and needs root, but sudo isn't installed; nothing changed"
    exit 1
  fi
  reason="system files to install or update"
  if [[ $action == unlink ]]; then
    reason="system files to remove"
  fi
  if ! ask_sudo_password_because "$tools_with_changes: $reason"; then
    log error "$tools_with_changes installs system files and sudo was refused; nothing changed"
    exit 1
  fi
}
