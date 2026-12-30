# Asks questions on the terminal and reads the answers.
#
# The questions go to /dev/tty, the terminal itself. That also works with
# "curl ... | bash", where stdin is dotyard's own code.

# The answer to the last question. Set by ask_for_answer.
TYPED_ANSWER=""

# The numbers the user picked from a list. Set by read_picked_numbers.
PICKED_NUMBERS=()

# The line the user picked from a list. Set by pick_one_by_number.
PICKED_ITEM=""

# Says whether there is a terminal to ask questions on.
has_terminal() {
  { true </dev/tty; } 2>/dev/null
}

# Stops the run when there is no terminal to ask on.
require_terminal() {
  if ! has_terminal; then
    log error "the setup screen needs a terminal; name tools instead, e.g. dotyard link nvim"
    exit 1
  fi
}

# Asks a yes or no question. Without a terminal the answer is no.
#   $1: the question
# Exit code: 0 for yes, 1 for no.
ask_yes_or_no() {
  local question="$1" answer=""
  if ! has_terminal; then
    log warn "no terminal to ask \"$question\"; treating it as no"
    return 1
  fi
  clear_progress_line
  printf '%s [y/N] ' "$question" >/dev/tty
  read -r answer </dev/tty || true
  write_to_log_file "INFO" "asked: $question -> ${answer:-<no answer>}"
  case "$answer" in
    y | Y | yes | Yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

# Asks a question and puts the answer in TYPED_ANSWER.
#   $1: the question
ask_for_answer() {
  printf '%s' "$1" >/dev/tty
  TYPED_ANSWER=""
  read -r TYPED_ANSWER </dev/tty || true
  write_to_log_file "INFO" "asked: $1-> ${TYPED_ANSWER:-<Enter>}"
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
    print_always "  Use numbers (1 3), ranges (2-4) or a."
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
          print_always "  \"$word\" isn't a range between 1 and $highest."
          return 1
        fi
        ;;
      *)
        first="$word"
        last="$word"
        if ! is_number_up_to "$word" "$highest"; then
          print_always "  \"$word\" isn't a number between 1 and $highest."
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
  print_always "$title"
  for item in "$@"; do
    number=$((number + 1))
    print_always "$(printf '  %2d) %s' "$number" "$item")"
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
    print_always "  a number from 1 to $#"
  done
}

# Prints the state of a tool for the lists: "installed, linked" for example, or
# "not installed".
#   $1: the tool
describe_tool_state() {
  local tool="$1" description=""
  if tool_is_installed "$tool"; then
    description="installed"
  elif [[ -z $(print_tool_package "$tool") ]] && ! tool_has_hook "$tool"; then
    description="install by hand"
  else
    description="not installed"
  fi
  # A tool without links counts as linked, but showing that says nothing.
  if [[ -n $(list_tool_links "$tool") ]] && tool_is_linked "$tool"; then
    description="$description, linked"
  fi
  echo "$description"
}
