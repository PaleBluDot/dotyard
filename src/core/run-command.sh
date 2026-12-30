# Runs commands that change the system.
#
# run_cmd shows and logs what it runs. With --dry-run it only says what it would
# run. run_cmd_as_root does the same as root. Every change has to go through one
# of these two, so that a dry run changes nothing.

# true when something was changed, or would be in a dry run. The commands set it
# to false before each tool, and look at it after.
SOMETHING_CHANGED=false

# true while a package manager runs: its output then shows only with --verbose.
HIDE_COMMAND_OUTPUT=false

# Runs a command. Its output is shown and also goes into the log file.
#   $@: the command and its arguments
# Exit code: the command's, or 0 in a dry run.
run_cmd() {
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would run: $*"
    return 0
  fi
  log info "running: $*"
  local output_line
  # </dev/null: many callers read a list in a loop, and the command must not
  # read from that list. With pipefail the exit code is the command's.
  "$@" </dev/null 2>&1 | while IFS= read -r output_line || [[ -n $output_line ]]; do
    if [[ ($QUIET != true && $HIDE_COMMAND_OUTPUT != true) || $VERBOSE == true ]]; then
      printf '%s\n' "$output_line"
    fi
    write_to_log_file "DEBUG" "  > $output_line"
  done
}

# Runs a command as root, through sudo when needed. sudo doesn't ask for the
# password here: ask_sudo_password did that at the start.
#   $@: the command and its arguments
# Exit code: the command's, or 0 in a dry run.
run_cmd_as_root() {
  # EUID is 0 when dotyard already runs as root, as in a container.
  if [[ $EUID -eq 0 ]]; then
    run_cmd "$@"
  else
    run_cmd sudo "$@"
  fi
}
