# Everything dotyard prints and writes to its log file.
#
# log prints a message with a level (error, warn, info, success, debug), out
# prints results, and ui prints what must always be seen. All of them also
# write to the log file. The exit and error traps are here too: they log how a
# run ended, and where it failed when a command stopped it.

# ISO 8601 time with a colon in the offset: 2026-10-12T16:20:01-04:00.
# BSD date (macOS) has no -I flag, so build it from +%z (-0400).
# Bash 4.2+ formats the time itself (printf %(…)T): no date process for
# every log line. macOS's /bin/bash 3.2 still uses date.
current_timestamp() {
  local ts
  if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 2))); then
    printf -v ts '%(%Y-%m-%dT%H:%M:%S%z)T' -1
  else
    ts="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  fi
  printf '%s:%s' "${ts%??}" "${ts: -2}"
}

# Append one line to the log file. Never fails the script.
write_to_log_file() {
  if [[ -n $LOG_FILE ]]; then
    printf '%s [%s] [%s] %s\n' "$(current_timestamp)" "$1" "$COMMAND_NAME" "$2" >>"$LOG_FILE" 2>/dev/null || true
  fi
}

# log <level> <message...>
# error, warn, debug -> stderr; info, success -> stdout.
# debug shows in the terminal only with --verbose; the file gets everything.
log() {
  local level="${1:-}"
  shift || true
  local message="$*"
  local label

  case "$level" in
    error)   label="ERROR" ;;
    warn)    label="WARN" ;;
    info)    label="INFO" ;;
    success) label="SUCCESS" ;;
    debug)   label="DEBUG" ;;
    *)
      label="ERROR"
      message="log() called with unknown level '$level': $message"
      level="error"
      ;;
  esac

  write_to_log_file "$label" "$message"

  case "$level" in
    error | warn)
      show_held_messages
      printf '[%s] %s\n' "$label" "$message" >&2
      ;;
    debug)
      if [[ $VERBOSE == true ]]; then
        printf '[%s] %s\n' "$label" "$message" >&2
      fi
      ;;
    *)
      if [[ $HOLDING_SUCCESS_MESSAGES == true && $level == success ]]; then
        HELD_SUCCESS_MESSAGES+="[$label] $message"$'\n'
      elif [[ $QUIET != true || $VERBOSE == true ]]; then
        show_held_messages
        printf '[%s] %s\n' "$label" "$message"
      fi
      ;;
  esac
}

# link/update: start holding one tool's success lines (not with -v, and
# not on the interactive screens, which print their own line per tool).
hold_success_messages() {
  HELD_SUCCESS_MESSAGES=""
  HOLDING_SUCCESS_MESSAGES=false
  if [[ $VERBOSE != true && $QUIET != true ]]; then
    HOLDING_SUCCESS_MESSAGES=true
  fi
}

# Print the held lines and stop holding: something is happening.
show_held_messages() {
  if [[ $HOLDING_SUCCESS_MESSAGES == true ]]; then
    HOLDING_SUCCESS_MESSAGES=false
    printf '%s' "$HELD_SUCCESS_MESSAGES"
    HELD_SUCCESS_MESSAGES=""
  fi
}

# End of one tool: nothing changed = one line, as on the interactive
# screen ("bat  installed, linked"); a change = the held lines.
TOOL_NAME_WIDTH=0
finish_held_messages() {
  local tool="$1" line name
  if [[ $HOLDING_SUCCESS_MESSAGES != true ]]; then
    return 0
  fi
  if [[ $SOMETHING_CHANGED == true ]]; then
    show_held_messages
    return 0
  fi
  HOLDING_SUCCESS_MESSAGES=false
  HELD_SUCCESS_MESSAGES=""
  # The name column is as wide as the longest name in this run.
  if [[ $TOOL_NAME_WIDTH -eq 0 ]]; then
    for name in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
      if [[ ${#name} -gt $TOOL_NAME_WIDTH ]]; then
        TOOL_NAME_WIDTH=${#name}
      fi
    done
  fi
  printf -v line '  %-*s  %s' "$TOOL_NAME_WIDTH" "$tool" "$(describe_tool_state "$tool")"
  print_result "$line"
}

# A full-width rule with a title, for -v: "===== installing x (brew) =====".
# No title = a plain rule.
print_separator_line() {
  local title="${1:+ $1 }" total=76 left right pad
  left=$(((total - ${#title}) / 2))
  right=$((total - ${#title} - left))
  printf -v pad '%*s' "$total" ""
  pad="${pad// /=}"
  printf '%s%s%s\n' "${pad:0:left}" "$title" "${pad:0:right}"
}

# Create the log folder and file. If that fails, keep going terminal-only.
create_log_file() {
  if mkdir -p "$LOG_DIR" 2>/dev/null && touch "$LOG_DIR/dotyard.log" 2>/dev/null; then
    LOG_FILE="$LOG_DIR/dotyard.log"
  else
    LOG_FILE=""
    log warn "can't write a log file in $LOG_DIR; logging to the terminal only"
  fi
}

# Runs when the script exits for any reason.
log_run_end() {
  local code="$1" command="$2"
  # set -e stopped the run: say where. Not for "exit N" (the script already
  # said why), and only when the last command is the failure remember_failed_command saw.
  if [[ $code -ne 0 && -n $FAILED_LINE && $command == "$FAILED_COMMAND" &&
    $command != exit && $command != "exit "* ]]; then
    log error "command failed (exit $code) at line $FAILED_LINE: $FAILED_COMMAND"
  fi
  # What's installed now, for the next run's config.yml check: after
  # wipe, the tools it removed are still listed for link to set up again.
  case "${COMMAND_NAME:-}" in
    link | unlink | update | wipe | interactive | add | remove) save_installed_tools ;;
  esac
  log debug "run finished, exit code $code"
}

# Runs when a command fails: remembers where, for log_run_end. It doesn't log
# itself: Bash 3.2 (macOS /bin/bash) also runs it for failures inside
# if/|| tests in functions and $(…), which aren't errors (Bash 4+ doesn't).
FAILED_LINE=""
FAILED_COMMAND=""
remember_failed_command() {
  FAILED_LINE="$1"
  FAILED_COMMAND="$2"
}

trap 'log_run_end $? "$BASH_COMMAND"' EXIT
trap 'remember_failed_command $LINENO "$BASH_COMMAND"' ERR

# Program output (tables, details): stdout, and a copy in the log file.
# Quiet mode keeps it in the log only.
print_result() {
  if [[ $QUIET != true || $VERBOSE == true ]]; then
    printf '%s\n' "$*"
  fi
  write_to_log_file "INFO" "$*"
}

# Interactive screens and their one-line results: always shown.
print_always() {
  printf '%s\n' "$*"
  write_to_log_file "INFO" "$*"
}
