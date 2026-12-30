# What happens when dotyard stops, for any reason.
#
# One trap remembers the last command that failed. Another one runs at the end:
# it puts back what a stopped run had moved aside, says where the run failed when
# nobody else did, cleans up after an install of dotyard or a dotyard init that was
# stopped, and saves which tools are installed now.

# The last command that failed, and where. Empty when nothing failed.
FAILED_COMMAND=""
FAILED_FILE=""
FAILED_LINE=""

# true while the setup screen asks its questions, before anything is changed.
SETUP_ASKS_QUESTIONS=false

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

# Makes dotyard stop with the usual exit code for a closed terminal (HUP) and for a
# program that ends it (TERM). Without this, log_run_end can't tell them from Ctrl-C. Bash
# first waits for the command that runs now, so that the package manager can finish.
stop_at_signals() {
  trap 'exit 129' HUP
  trap 'exit 143' TERM
}

# Runs when dotyard stops.
#   $1: the exit code
#   $2: the last command that ran
log_run_end() {
  local exit_code="$1" last_command="$2" journal_priority=info stopped_by=""
  # The normal value. Ctrl-C during a "while IFS= read" gets here with the empty IFS
  # of that read, and the code below would then not split lines into words.
  local IFS=$' \t\n'
  # For Ctrl-C at the moment when run_cmd starts or ends a command. Otherwise it is
  # done already, and this does nothing.
  undo_unfinished_replacement || true
  # A second signal must not stop the rest halfway.
  trap '' HUP TERM
  # Before any message: after a closed terminal, printing one can fail.
  if [[ -n $PACKAGES_BEING_INSTALLED ]]; then
    remember_interrupted_package || true
  fi
  # Ctrl-C at a moment when run_cmd didn't run a command. It has said it otherwise.
  # Bash exits with 130 then, but gives this trap a 0. A run that isn't stopped never
  # ends with 0 while there is work in progress.
  case "$exit_code" in
    0 | 130) stopped_by="Ctrl-C" ;;
    129) stopped_by="a closed terminal or a lost connection" ;;
    143) stopped_by="another program" ;;
  esac
  if [[ -n $stopped_by && -n $WORK_IN_PROGRESS ]]; then
    if [[ $exit_code -eq 0 ]]; then
      exit_code=130
    fi
    # || true: nobody may be there to read it.
    log error "$(print_interrupted_work "$stopped_by")" || true
    print_how_to_go_on || true
  # The same for Ctrl-C at a question of the setup screen, or at sudo's.
  elif [[ ($exit_code -eq 0 || $exit_code -eq 130) && $SETUP_ASKS_QUESTIONS == true ]]; then
    exit_code=130
    # The terminal shows ^C on the line of the question.
    print_always ""
    print_setup_cancelled
  # The run stopped at a command that failed: say which one. Not after an
  # "exit 1" in the code, because then the reason was already printed. The
  # remembered failure only counts when it is also the last command.
  elif [[ $exit_code -ne 0 && -n $FAILED_LINE && $last_command == "$FAILED_COMMAND" &&
    $last_command != exit && $last_command != "exit "* ]]; then
    log error "command failed (exit $exit_code) at $(print_failed_place): $FAILED_COMMAND"
  fi
  if [[ $DOWNLOAD_FOLDER_IN_USE == true ]]; then
    remove_download_folder
  fi
  remove_unused_init_folder
  # The next run compares dotyard.conf with what is installed now. After wipe,
  # the tools it removed are still in dotyard.conf, for link to set up again.
  case "$COMMAND_NAME" in
    link | unlink | update | wipe | setup | add | remove) save_installed_tools ;;
  esac
  log debug "run finished, exit code $exit_code"
  if [[ $exit_code -ne 0 ]]; then
    journal_priority=err
  fi
  write_to_journal "$journal_priority" "run finished: $COMMAND_NAME, exit code $exit_code"
}

trap 'log_run_end $? "$BASH_COMMAND"' EXIT
stop_at_signals
trap 'remember_failed_command "${BASH_SOURCE[0]:-}" "$LINENO" "$BASH_COMMAND"' ERR
