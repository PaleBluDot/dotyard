# Asks questions on the terminal and reads the answers.
#
# The questions go to /dev/tty, the terminal itself. That also works with
# "curl ... | bash", where stdin is dotyard's own code.

# The answer to the last question. Set by ask_for_answer.
TYPED_ANSWER=""

# false when the last question got no answer: Ctrl-D, or a closed terminal. Set by
# ask_for_answer.
ANSWER_WAS_READ=true

# The numbers the user picked from a list. Set by read_picked_numbers.
PICKED_NUMBERS=()

# The line the user picked from a list. Set by pick_one_by_number.
PICKED_ITEM=""

# true while setup does its work. The user said yes to the summary, which lists what
# is replaced, so the questions about that aren't asked again.
YES_COVERS_ALL_QUESTIONS=false

# Says whether there is a terminal to ask questions on.
has_terminal() {
  { true </dev/tty; } 2>/dev/null
}

# Stops the run when there is no terminal to ask on.
#   $1: what needs it, for the message
#   $2: the command that does the same with the name of a tool
require_terminal() {
  if ! has_terminal; then
    log error "$1 needs a terminal; name tools instead, e.g. dotyard $2 nvim"
    exit 1
  fi
}

# Prints a line of a list or a summary on the terminal itself, and writes it to the
# log file. The user needs it to answer a question, so it has to be seen also when
# dotyard's output goes to a file.
#   $1: the line
print_on_terminal() {
  set_text_without_control_characters "$1"
  printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS" >/dev/tty
  write_to_log_file "INFO" "$1"
}

# Asks a yes or no question. Without a terminal the answer is no.
#   $1: the question
#   $2: yes when only Enter means yes (optional). Otherwise it means no.
# Exit code: 0 for yes, 1 for no.
ask_yes_or_no() {
  local question="$1" answer_for_enter="${2:-no}" choices="[y/N]" answer=""
  if [[ $YES_COVERS_ALL_QUESTIONS == true ]]; then
    write_to_log_file "INFO" "not asked, because of the yes to the summary: $question"
    return 0
  fi
  if [[ $answer_for_enter == yes ]]; then
    choices="[Y/n]"
  fi
  if ! has_terminal; then
    log warn "no terminal to ask \"$question\"; treating it as no"
    return 1
  fi
  clear_progress_line
  printf '%s %s ' "$question" "$choices" >/dev/tty
  # When reading fails, nobody pressed Enter, so that is a no.
  read -r answer </dev/tty || answer_for_enter=no
  write_to_log_file "INFO" "asked: $question -> ${answer:-<no answer>}"
  case "${answer:-$answer_for_enter}" in
    y | Y | yes | Yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

# Asks a question and puts the answer in TYPED_ANSWER.
#   $1: the question
#   $2: private to keep the answer out of the log (optional)
ask_for_answer() {
  local logged_answer
  printf '%s' "$1" >/dev/tty
  TYPED_ANSWER=""
  ANSWER_WAS_READ=true
  read -r TYPED_ANSWER </dev/tty || ANSWER_WAS_READ=false
  logged_answer="${TYPED_ANSWER:-<Enter>}"
  if [[ -n $TYPED_ANSWER && ${2:-} == private ]]; then
    logged_answer="<not logged>"
  fi
  write_to_log_file "INFO" "asked: $1-> $logged_answer"
}

# Says whether the last typed answer means that the user wants to leave: q, or the
# Escape key, which the terminal passes on as a character.
answer_means_leave() {
  [[ $TYPED_ANSWER == q || $TYPED_ANSWER == Q || $TYPED_ANSWER == $'\e'* ]]
}

# Says whether a text is a whole number from 1 to a highest number.
#   $1: the text
#   $2: the highest number
is_number_up_to() {
  [[ $1 =~ ^[1-9][0-9]*$ ]] && (($1 <= $2))
}

# Turns an answer like "1 3 5-7" or "a" (all) into numbers, in PICKED_NUMBERS.
#   $1: the answer
#   $2: the highest number that can be picked
# Exit code: 1 when a part of the answer is wrong, after saying so.
read_picked_numbers() {
  # Commas are the same as spaces.
  local answer="${1//,/ }" highest="$2" word first last number
  PICKED_NUMBERS=()
  # The answer is split into words below, without quotes. Stop * and ? here, or
  # Bash would turn them into file names.
  if [[ $answer == *[!0-9A-Za-z\ -]* ]]; then
    print_on_terminal "  Use numbers (1 3), ranges (2-4) or a."
    return 1
  fi
  for word in $answer; do
    case "$word" in
      a | A | all)
        first=1
        last="$highest"
        ;;
      *-*)
        first="${word%-*}"
        last="${word#*-}"
        if ! is_number_up_to "$first" "$highest" || ! is_number_up_to "$last" "$highest" || ((first > last)); then
          print_on_terminal "  \"$word\" isn't a range between 1 and $highest."
          return 1
        fi
        ;;
      *)
        first="$word"
        last="$word"
        if ! is_number_up_to "$word" "$highest"; then
          print_on_terminal "  \"$word\" isn't a number between 1 and $highest."
          return 1
        fi
        ;;
    esac
    for ((number = first; number <= last; number++)); do
      PICKED_NUMBERS+=("$number")
    done
  done
}

# Shows a numbered list and asks for one number, until the answer is right. Puts
# the line that was picked in PICKED_ITEM.
#   $1: the title above the list
#   $2: the question
#   $3: what PICKED_ITEM gets when the user only presses Enter
#   $4 and on: the lines of the list
# Exit code: 1 when the user wants to leave.
pick_one_by_number() {
  local title="$1" question="$2" answer_for_enter="$3" item number=0
  shift 3
  print_on_terminal "$title"
  for item in "$@"; do
    number=$((number + 1))
    print_on_terminal "$(printf '  %2d) %s' "$number" "$item")"
  done
  while true; do
    ask_for_answer "$question"
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      PICKED_ITEM="$answer_for_enter"
      return 0
    fi
    if is_number_up_to "$TYPED_ANSWER" "$#"; then
      # ${!name} is the value of the variable with that name: here $1, $2, ...
      PICKED_ITEM="${!TYPED_ANSWER}"
      return 0
    fi
    print_on_terminal "  a number from 1 to $#"
  done
}

# What set_tool_state found out about a tool.
TOOL_IS_INSTALLED=false
TOOL_IS_LINKED=false   # also true for a tool without links
TOOL_STATE_TEXT=""     # for the lists, such as "installed, linked"

# Finds out the state of a tool, and sets the three variables above.
#   $1: the tool
#   $2: true when it is installed. Looking that up is slow, so the caller does it.
set_tool_state() {
  local tool="$1"
  TOOL_IS_INSTALLED="$2"
  set_tool_package "$tool"
  if [[ $TOOL_IS_INSTALLED == true ]]; then
    TOOL_STATE_TEXT="installed"
  elif tool_field_equals "$tool" IS_ONLY_HOOK 1; then
    # It can be no program at all, so there may be nothing to install.
    TOOL_STATE_TEXT="only a hook"
  elif [[ -z $TOOL_PACKAGE ]] && ! tool_has_hook "$tool"; then
    TOOL_STATE_TEXT="install by hand"
  else
    TOOL_STATE_TEXT="not installed"
  fi
  TOOL_IS_LINKED=false
  if tool_is_linked "$tool"; then
    TOOL_IS_LINKED=true
    # A tool without links counts as linked, but showing that says nothing.
    if [[ -n $(list_tool_links "$tool") ]]; then
      TOOL_STATE_TEXT+=", linked"
    fi
  fi
}

# Prints the state of a tool for the lists: "installed, linked" for example, or
# "not installed".
#   $1: the tool
describe_tool_state() {
  local is_installed=false
  if tool_is_installed "$1"; then
    is_installed=true
  fi
  set_tool_state "$1" "$is_installed"
  echo "$TOOL_STATE_TEXT"
}
