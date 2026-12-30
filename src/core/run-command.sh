# Runs commands that change the system.
#
# run_cmd shows and logs what it runs. With --dry-run it only says what it would
# run. run_cmd_as_root does the same as root. Every change has to go through one
# of these two, so that a dry run changes nothing.
#
# Ctrl-C while a command runs stops the whole run with exit code 130. A loop over
# tools relies on that: a run_cmd that returns wasn't interrupted, so the loop can
# count a failure and go on with the next tool. The loop only has to
#   - set WORK_IN_PROGRESS before each tool, and empty it after the last one,
#   - add each tool that is done to FINISHED_WORK,
# so that the message can say what was finished. "exit" only ends a subshell, so a
# loop that runs its tools inside ( ), $(...) or a pipe must stop by itself when
# that gives exit code 130.

# true when something was changed, or would be in a dry run. The commands set it
# to false before each tool, and look at it after.
SOMETHING_CHANGED=false

# true while a package manager runs: its output then shows only with --verbose.
HIDE_COMMAND_OUTPUT=false

# The tool or package that is being set up, and the ones that this run has set up,
# with commas between. A loop over tools sets them, for the message after Ctrl-C.
WORK_IN_PROGRESS=""
FINISHED_WORK=""

# The choices from the setup screen that aren't saved yet, with commas between, for
# the same message. Set by apply_picked_tools and apply_picked_shell.
CHOICES_TO_PICK_AGAIN=""

# true when Ctrl-C was pressed while run_cmd ran a command.
COMMAND_WAS_INTERRUPTED=false

# Prints what stopped the run, what was finished and what wasn't.
#   $1: what stopped it, such as Ctrl-C
print_interrupted_work() {
  local message="stopped by $1"
  if [[ -n $WORK_IN_PROGRESS ]]; then
    message+="; set up in this run: ${FINISHED_WORK:-nothing}; not finished: $WORK_IN_PROGRESS, and what comes after it"
  fi
  echo "$message"
}

# Says how to go on after Ctrl-C stopped the work of the setup screen. dotyard.conf
# only has the tools that were done, so the other choices are forgotten. When all of
# them are saved, dotyard link does the rest.
print_how_to_go_on() {
  if [[ $COMMAND_NAME != setup || -z $WORK_IN_PROGRESS ]]; then
    return 0
  fi
  if [[ -n $CHOICES_TO_PICK_AGAIN ]]; then
    print_always "To go on, run dotyard setup and pick the rest again: $CHOICES_TO_PICK_AGAIN"
  else
    print_always "Your choices are saved. To go on, run: dotyard link"
  fi
}

# Stops the run after Ctrl-C, with exit code 130, as other programs do. Says what
# was finished and what wasn't. For Ctrl-C at another moment, such as at a question
# or in a hook, Bash stops the run itself, and log_run_end says it.
#   $1: the exit code of the command that was interrupted
#   $2: that command
stop_interrupted_run() {
  local message
  # Before anything is printed: that can fail too. Not in print_interrupted_work, which
  # runs in a subshell.
  undo_unfinished_replacement
  remember_interrupted_package
  # They are remembered now, so log_run_end doesn't have to do it again.
  forget_packages_being_installed
  message="$(print_interrupted_work Ctrl-C)"
  # A command can finish in spite of Ctrl-C: apt first completes a package that it is
  # unpacking or setting up.
  if [[ $1 -eq 0 ]]; then
    message+="; the last command did finish: $2"
  else
    message+="; the last command was stopped: $2"
  fi
  log error "$message"
  print_how_to_go_on
  # It is said here, so log_run_end doesn't have to.
  WORK_IN_PROGRESS=""
  exit 130
}

# Shows a line of a command's output, unless it is hidden, and writes it to the log
# file. Both without logins and tokens in addresses.
#   $1: the line
show_and_log_output_line() {
  # Programs from Windows end a line with a carriage return too.
  local line_for_screen="${1%$'\r'}"
  # Once for both, because this is slow for a very long line.
  set_message_without_passwords "$1"
  write_clean_text_to_log_file "DEBUG" "  > $MESSAGE_WITHOUT_PASSWORDS"
  if [[ ($QUIET == true || $HIDE_COMMAND_OUTPUT == true) && $VERBOSE != true ]]; then
    return 0
  fi
  # A program such as apt shows its progress by going back to the start of the line
  # with a carriage return. Only what it wrote last stays on a terminal.
  if [[ $line_for_screen == *$'\r'* ]]; then
    set_message_without_passwords "${line_for_screen##*$'\r'}"
  fi
  printf '%s\n' "$MESSAGE_WITHOUT_PASSWORDS"
}

# Runs a command. Its output is shown line by line, and also goes into the log file:
# see show_and_log_output_line. Stops the run when the command is interrupted with
# Ctrl-C.
#   $@: the command and its arguments
# Exit code: the command's, or 0 in a dry run.
run_cmd() {
  SOMETHING_CHANGED=true
  # safe_git and safe_gh are functions of dotyard that run git and gh. Show those names,
  # so that the user can copy the command.
  local shown_command="$*"
  shown_command="${shown_command#safe_}"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would run: $shown_command"
    return 0
  fi
  log info "running: $shown_command"
  local output_line exit_code=0
  # Ctrl-C reaches dotyard and the command. Bash runs this trap when the command has
  # ended. It is needed because the exit code doesn't always tell: a program can end
  # with a code of its own, or finish its work first.
  # sudo runs the command in a terminal of its own, but it leaves Ctrl-C on the
  # user's terminal to everyone there, because the output goes to a pipe here.
  COMMAND_WAS_INTERRUPTED=false
  trap 'COMMAND_WAS_INTERRUPTED=true' INT
  # </dev/null: many callers read a list in a loop, and the command must not
  # read from that list. With pipefail the exit code is the command's.
  "$@" </dev/null 2>&1 | {
    # Keep reading after Ctrl-C: the command can still have to clean up, and it
    # would be killed when nobody reads its output. The same after a closed terminal.
    trap '' INT HUP TERM
    while IFS= read -r output_line || [[ -n $output_line ]]; do
      show_and_log_output_line "$output_line"
    done
  } || exit_code=$?
  if [[ $REPLACEMENT_IN_PROGRESS == true ]]; then
    # Ctrl-C has to put the user's file back again. See link/create-symlink.sh.
    undo_replacement_when_stopped
  else
    trap - INT
  fi
  # 130 is a command that was ended by an interrupt that only the command got.
  if [[ $COMMAND_WAS_INTERRUPTED == true || $exit_code -eq 130 ]]; then
    stop_interrupted_run "$exit_code" "$shown_command"
  fi
  return "$exit_code"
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
