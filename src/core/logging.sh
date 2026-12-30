# Everything dotyard prints and writes to its log file.
#
# log prints a message with a level (error, warn, info, success, unchanged, debug),
# print_result prints results such as tables, and print_always prints what must
# always be seen. All three also write to the log file.
#
# The start and end of a run, what it changed, its warnings and its errors also go
# to the system's journal, where journalctl shows them. docs/logging.md says what
# goes where.

# The current time. Set by set_current_timestamp.
CURRENT_TIMESTAMP=""

# The value of Bash's own SECONDS when CURRENT_TIMESTAMP was set with date.
SECOND_OF_TIMESTAMP=""

# Puts the current time in CURRENT_TIMESTAMP, in ISO 8601 with a colon in the time
# zone: 2026-10-12T16:20:01-04:00. It doesn't print it, because $(...) starts a
# process, and that is slow for every line of a command's output.
set_current_timestamp() {
  local time_without_colon
  # Bash 4.2 and up format the time themselves. macOS has Bash 3.2, so it uses date,
  # but only when a new second has started.
  if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 2))); then
    printf -v time_without_colon '%(%Y-%m-%dT%H:%M:%S%z)T' -1
  elif [[ $SECONDS == "$SECOND_OF_TIMESTAMP" ]]; then
    return 0
  else
    SECOND_OF_TIMESTAMP="$SECONDS"
    time_without_colon="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  fi
  # The time zone comes as -0400. Put a colon before its last two digits.
  CURRENT_TIMESTAMP="${time_without_colon%??}:${time_without_colon: -2}"
}

# Prints the current time, for a text such as the first lines of a file.
current_timestamp() {
  set_current_timestamp
  printf '%s' "$CURRENT_TIMESTAMP"
}

# A text without control characters. Set by set_text_without_control_characters.
TEXT_WITHOUT_CONTROL_CHARACTERS=""

# Takes the control characters out of a text, and puts the result in
# TEXT_WITHOUT_CONTROL_CHARACTERS. A name or a file in the dotfiles repo can have
# them, and a terminal acts on them: they can hide or change what is on the screen.
# A tab or a line break becomes a space, because a name with a line break in it could
# add a line that looks like one of dotyard's own messages. So a message is always one
# line. For a text with more lines, call this or log for each line.
#   $1: the text
set_text_without_control_characters() {
  local cleaned_text
  TEXT_WITHOUT_CONTROL_CHARACTERS="$1"
  # Most texts have none, so there is nothing to do.
  if [[ $1 != *[[:cntrl:]]* ]]; then
    return 0
  fi
  cleaned_text="${1//$'\t'/ }"
  cleaned_text="${cleaned_text//$'\n'/ }"
  TEXT_WITHOUT_CONTROL_CHARACTERS="${cleaned_text//[[:cntrl:]]/}"
}

# A message without passwords. Set by set_message_without_passwords.
MESSAGE_WITHOUT_PASSWORDS=""

# Takes the user name and password, or token, out of every URL in a message, and
# puts the result in MESSAGE_WITHOUT_PASSWORDS: https://me:secret@example.com
# becomes https://example.com. The URL of a git clone can have them. A password can
# have a / or an @ in it, so everything up to the last @ goes. That is too much when
# the @ is in the path, but better than too little. Also cuts off
# everything from the ? in a URL, where a token can be: https://example.com/a?key=b
# becomes https://example.com/a. Takes the control characters out too.
#   $1: the message
set_message_without_passwords() {
  local message login_part url_with_query text_before
  set_text_without_control_characters "$1"
  message="$TEXT_WITHOUT_CONTROL_CHARACTERS"
  # In a variable, because Bash versions disagree on quotes after =~.
  local login_pattern='://[^[:space:]]*@'
  local query_pattern='://[^?[:space:]]*[?][^[:space:]]*'
  while [[ $message =~ $login_pattern ]]; do
    login_part="${BASH_REMATCH[0]}"
    text_before="${message%%"$login_part"*}"
    # What comes after it is taken by its place: ${message#*"$login_part"} needs
    # seconds for a very long line.
    message="$text_before://${message:${#text_before}+${#login_part}}"
  done
  while [[ $message =~ $query_pattern ]]; do
    url_with_query="${BASH_REMATCH[0]}"
    text_before="${message%%"$url_with_query"*}"
    message="$text_before${url_with_query%%[?]*}${message:${#text_before}+${#url_with_query}}"
  done
  MESSAGE_WITHOUT_PASSWORDS="$message"
}

# Adds one line to the log file, when there is one. Never stops the run.
#   $1: the level, such as INFO
#   $2: the message
write_to_log_file() {
  if [[ -n $LOG_FILE ]]; then
    set_message_without_passwords "$2"
    write_clean_text_to_log_file "$1" "$MESSAGE_WITHOUT_PASSWORDS"
  fi
}

# The same, for a text that went through set_message_without_passwords already.
# Any other text has to go to write_to_log_file: it can have a password in it.
#   $1: the level, such as INFO
#   $2: the text
write_clean_text_to_log_file() {
  if [[ -n $LOG_FILE ]]; then
    set_current_timestamp
    printf '%s [%s] [%s] %s\n' "$CURRENT_TIMESTAMP" "$1" "$COMMAND_NAME" "$2" >>"$LOG_FILE" 2>/dev/null || true
  fi
}

# Sets JOURNAL_IS_AVAILABLE. macOS has the logger command but no journal, and
# containers and Git Bash often have neither. The folder is there when systemd's
# journal runs. This starts no process, so it costs nothing.
find_journal() {
  if [[ -d /run/systemd/journal ]] && command -v logger >/dev/null 2>&1; then
    JOURNAL_IS_AVAILABLE=true
  fi
}

# Adds one message to the system's journal, when there is one. Never stops the
# run. Other people can read the journal, and it may be sent to another machine,
# so no secret may ever go in: also not what a program such as op printed.
#   $1: the priority: err, warning, notice or info
#   $2: the message
write_to_journal() {
  if [[ $JOURNAL_IS_AVAILABLE != true ]]; then
    return 0
  fi
  set_message_without_passwords "$2"
  # Not with --id=$$: root without all its rights, as in a container, may not send
  # another process's number, and the message is lost.
  # </dev/null: many callers read a list in a loop, and logger must not read from
  # that list.
  logger --tag dotyard --priority "user.$1" -- "$MESSAGE_WITHOUT_PASSWORDS" </dev/null >/dev/null 2>&1 || true
}

# Sends a message of log to the journal, when its level belongs there.
#   $1: the level: error, warn, info, success, unchanged or debug
#   $2: the message
write_log_message_to_journal() {
  case "$1" in
    error) write_to_journal err "$COMMAND_NAME: $2" ;;
    warn) write_to_journal warning "$COMMAND_NAME: $2" ;;
    success)
      # Only what this run changed, and a dry run changes nothing. The level
      # unchanged is never sent: "already linked" for every tool would be hundreds
      # of messages that say nothing happened.
      if [[ $DRY_RUN != true ]]; then
        write_to_journal notice "$COMMAND_NAME: $2"
      fi
      ;;
  esac
}

# Prints a message and writes it to the log file. Errors, warnings and changes
# also go to the journal. Errors, warnings and debug messages are printed on
# stderr, the others on stdout. The terminal shows debug messages only with
# --verbose, and info, success and unchanged not on the quiet screens.
#   $1: the level: error, warn, info, success, unchanged or debug. success is for
#       what this run changed, unchanged for what was right already. They look the
#       same, but only success goes to the journal.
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
    success | unchanged) label="SUCCESS" ;;
    debug)   label="DEBUG" ;;
    *)
      # A mistake in dotyard's own code. Show the message anyway.
      label="ERROR"
      message="log() called with unknown level '$level': $message"
      level="error"
      ;;
  esac

  # The terminal can be shared or recorded, so no password there either.
  set_message_without_passwords "$message"
  message="$MESSAGE_WITHOUT_PASSWORDS"
  write_clean_text_to_log_file "$label" "$message"
  write_log_message_to_journal "$level" "$message"

  case "$level" in
    error | warn)
      clear_progress_line
      show_held_messages
      printf '[%s] %s\n' "$label" "$message" >&2
      ;;
    debug)
      if [[ $VERBOSE == true ]]; then
        printf '[%s] %s\n' "$label" "$message" >&2
      fi
      ;;
    info | success | unchanged)
      if [[ $HOLDING_SUCCESS_MESSAGES == true && $level != info ]]; then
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
    set_text_without_control_characters "$1"
    printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS"
  fi
  write_to_log_file "INFO" "$1"
}

# Prints a line that must always be seen, also on the quiet screens, and writes
# it to the log file.
#   $1: the line
print_always() {
  set_text_without_control_characters "$1"
  printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS"
  write_to_log_file "INFO" "$1"
}

# Prints a text of more than one line with print_always. Not for a text with a name in
# it that can have a line break.
#   $1: the lines
print_always_lines() {
  local line
  while IFS= read -r line; do
    print_always "$line"
  done <<<"$1"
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

# Makes a log file that only the user can read, because command output can have
# private things in it. A log that is there keeps its text and gets the same rights.
#   $1: the full path. Its folder has to be there.
# Exit code: 1 when the file can't be written.
make_private_log_file() {
  touch "$1" 2>/dev/null || return 1
  # Not for something like /dev/null, which every program needs. Not being allowed
  # to change the rights is no reason to be without a log.
  if [[ -f $1 ]]; then
    chmod 600 "$1" 2>/dev/null || true
  fi
}

# Makes the log folder and file, and sets LOG_FILE. Only the user can open them.
# When that isn't possible, it says so and the run goes on without a log file.
create_log_file() {
  if mkdir -p "$LOG_DIR" 2>/dev/null; then
    chmod 700 "$LOG_DIR" 2>/dev/null || true
  fi
  if make_private_log_file "$LOG_DIR/dotyard.log"; then
    LOG_FILE="$LOG_DIR/dotyard.log"
  else
    LOG_FILE=""
    log warn "can't write a log file in $LOG_DIR; logging to the terminal only"
  fi
}
