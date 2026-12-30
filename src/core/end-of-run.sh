# What happens when dotyard stops, for any reason.
#
# One trap remembers the last command that failed. Another one runs at the end:
# it says where the run failed when nobody else did, and saves which tools are
# installed now.

# The last command that failed, and where. Empty when nothing failed.
FAILED_COMMAND=""
FAILED_FILE=""
FAILED_LINE=""

# Remembers a command that failed. It doesn't print anything: Bash 3.2 also runs
# this trap for commands that may fail, such as the ones tested by an if.
#   $1: the file it is in
#   $2: the line in that file
#   $3: the command
remember_failed_command() {
  FAILED_FILE="$1"
  FAILED_LINE="$2"
  FAILED_COMMAND="$3"
}

# Prints where the remembered command is. In a clone that is a file in src/ and
# its line: "src/link/clone-repos.sh line 12". In the combined file it is only
# the line.
print_failed_place() {
  case "$FAILED_FILE" in
    */src/*.sh) echo "src/${FAILED_FILE##*/src/} line $FAILED_LINE" ;;
    *) echo "line $FAILED_LINE" ;;
  esac
}

# Runs when dotyard stops.
#   $1: the exit code
#   $2: the last command that ran
log_run_end() {
  local exit_code="$1" last_command="$2"
  # The run stopped at a command that failed: say which one. Not after an
  # "exit 1" in the code, because then the reason was already printed. The
  # remembered failure only counts when it is also the last command.
  if [[ $exit_code -ne 0 && -n $FAILED_LINE && $last_command == "$FAILED_COMMAND" &&
    $last_command != exit && $last_command != "exit "* ]]; then
    log error "command failed (exit $exit_code) at $(print_failed_place): $FAILED_COMMAND"
  fi
  # The next run compares config.yml with what is installed now. After wipe,
  # the tools it removed are still in config.yml, for link to set up again.
  case "$COMMAND_NAME" in
    link | unlink | update | wipe | interactive | add | remove) save_installed_tools ;;
  esac
  log debug "run finished, exit code $exit_code"
  if [[ $exit_code -eq 0 ]]; then
    write_to_journal info "run finished: $COMMAND_NAME, exit code 0"
  else
    write_to_journal err "run finished: $COMMAND_NAME, exit code $exit_code"
  fi
}

trap 'log_run_end $? "$BASH_COMMAND"' EXIT
trap 'remember_failed_command "${BASH_SOURCE[0]:-}" "$LINENO" "$BASH_COMMAND"' ERR
