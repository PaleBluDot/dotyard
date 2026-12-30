# Everything dotyard prints and writes to its log file.
#
# log prints a message with a level (error, warn, info, success, debug),
# print_result prints results such as tables, and print_always prints what must
# always be seen. All three also write to the log file.

# Prints the current time in ISO 8601, with a colon in the time zone:
# 2026-10-12T16:20:01-04:00.
current_timestamp() {
  local time_without_colon
  # Bash 4.2 and up format the time themselves, which saves starting the date
  # program for every log line. macOS has Bash 3.2, so it uses date.
  if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 2))); then
    printf -v time_without_colon '%(%Y-%m-%dT%H:%M:%S%z)T' -1
  else
    time_without_colon="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  fi
  # The time zone comes as -0400. Put a colon before its last two digits.
  printf '%s:%s' "${time_without_colon%??}" "${time_without_colon: -2}"
}

# Adds one line to the log file, when there is one. Never stops the run.
#   $1: the level, such as INFO
#   $2: the message
write_to_log_file() {
  if [[ -n $LOG_FILE ]]; then
    printf '%s [%s] [%s] %s\n' "$(current_timestamp)" "$1" "$COMMAND_NAME" "$2" >>"$LOG_FILE" 2>/dev/null || true
  fi
}

# Prints a message and writes it to the log file. Errors, warnings and debug
# messages go to stderr, info and success to stdout. The terminal shows debug
# messages only with --verbose, and info and success not on the quiet screens.
#   $1: the level: error, warn, info, success or debug
#   $2 and on: the message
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
      # A mistake in dotyard's own code. Show the message anyway.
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
    info | success)
      if [[ $HOLDING_SUCCESS_MESSAGES == true && $level == success ]]; then
        # Shown later, or not at all. See hold-success-messages.sh.
        HELD_SUCCESS_MESSAGES+="[$label] $message"$'\n'
      elif [[ $QUIET != true || $VERBOSE == true ]]; then
        show_held_messages
        printf '[%s] %s\n' "$label" "$message"
      fi
      ;;
  esac
}

# Prints a line of a command's result, such as a table row, and writes it to
# the log file. The quiet screens only write it to the log file.
#   $1: the line
print_result() {
  if [[ $QUIET != true || $VERBOSE == true ]]; then
    printf '%s\n' "$1"
  fi
  write_to_log_file "INFO" "$1"
}

# Prints a line that must always be seen, also on the quiet screens, and writes
# it to the log file.
#   $1: the line
print_always() {
  printf '%s\n' "$1"
  write_to_log_file "INFO" "$1"
}

# Prints a line of = signs, 76 wide, with a title in the middle:
# "===== installing x (brew) =====". --verbose puts one above and below the
# output of a package manager.
#   $1: the title. Without one, the whole line is = signs.
print_separator_line() {
  local title="${1:+ $1 }"
  local line_width=76 left_width right_width equal_signs
  left_width=$(((line_width - ${#title}) / 2))
  right_width=$((line_width - ${#title} - left_width))
  # A line of spaces, with every space turned into an = sign.
  printf -v equal_signs '%*s' "$line_width" ""
  equal_signs="${equal_signs// /=}"
  printf '%s%s%s\n' "${equal_signs:0:left_width}" "$title" "${equal_signs:0:right_width}"
}

# Makes the log folder and file, and sets LOG_FILE. When that isn't possible,
# it says so and the run goes on without a log file.
create_log_file() {
  if mkdir -p "$LOG_DIR" 2>/dev/null && touch "$LOG_DIR/dotyard.log" 2>/dev/null; then
    LOG_FILE="$LOG_DIR/dotyard.log"
  else
    LOG_FILE=""
    log warn "can't write a log file in $LOG_DIR; logging to the terminal only"
  fi
}
