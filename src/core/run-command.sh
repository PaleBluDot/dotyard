# Runs commands that change the system.
#
# run_cmd shows and logs what it runs, and only says what it would run with
# --dry-run. run_cmd_as_root does the same as root. Use one of
# these for changes, so a dry run only shows them.

# Run a command that changes the system. Its output shows in the terminal
# and goes into the log file line by line. Honors --dry-run.
SOMETHING_CHANGED=false   # set by run_cmd: something was changed (or would be, in a dry run)
HIDE_COMMAND_OUTPUT=false   # set by _pm: the package manager's own output shows only with -v
run_cmd() {
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would run: $*"
    return 0
  fi
  log info "running: $*"
  local line
  # With pipefail, the pipeline's exit code is the command's, not the loop's.
  # </dev/null: the command can't eat input meant for a loop around run_cmd.
  "$@" </dev/null 2>&1 | while IFS= read -r line || [[ -n $line ]]; do
    if [[ ( $QUIET != true && $HIDE_COMMAND_OUTPUT != true ) || $VERBOSE == true ]]; then
      printf '%s\n' "$line"
    fi
    write_to_log_file "DEBUG" "  > $line"
  done
}

# Run a command as root: directly when already root (a container), else
# through sudo (dotyard was started with sudo, so it doesn't ask again).
run_cmd_as_root() {
  if [[ $EUID -eq 0 ]]; then
    run_cmd "$@"
  else
    run_cmd sudo "$@"
  fi
}
