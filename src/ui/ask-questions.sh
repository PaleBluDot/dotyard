# Asks questions on the terminal and reads the answers.
#
# confirm asks yes or no, ask_for_answer reads a line, and read_picked_numbers turns an answer
# like "1 3-5" into picks. describe_tool_state is the short state shown next to a tool.

# Ask yes/no on the terminal. /dev/tty works even under curl | bash, where
# stdin is the script itself. No terminal = no.
ask_yes_or_no() {
  local question="$1" answer=""
  if ! { true </dev/tty; } 2>/dev/null; then
    log warn "no terminal to ask \"$question\"; treating it as no"
    return 1
  fi
  printf '%s [y/N] ' "$question" >/dev/tty
  read -r answer </dev/tty || true
  write_to_log_file "INFO" "asked: $question -> ${answer:-<no answer>}"
  case "$answer" in
    y | Y | yes | Yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

TYPED_ANSWER=""

# Interactive mode reads answers from the terminal.
require_terminal() {
  if ! { true </dev/tty; } 2>/dev/null; then
    log error "interactive mode needs a terminal; name tools instead, e.g. dotyard link nvim"
    exit 1
  fi
}

# Show a prompt and read one line from the terminal into TYPED_ANSWER.
ask_for_answer() {
  printf '%s' "$1" >/dev/tty
  TYPED_ANSWER=""
  read -r TYPED_ANSWER </dev/tty || true
  write_to_log_file "INFO" "asked: $1-> ${TYPED_ANSWER:-<Enter>}"
}

# Turn picks like "1 3 5-7" or "a" into numbers between 1 and max, in
# PICKED_NUMBERS. Returns 1, with a message, when something isn't a valid pick.
PICKED_NUMBERS=()
read_picked_numbers() {
  local input="${1//,/ }" max="$2" word from to i
  PICKED_NUMBERS=()
  # Only digits, letters, spaces and dashes: keeps * and ? from being
  # expanded as file names when $input is split into words below.
  if [[ $input == *[!0-9A-Za-z\ -]* ]]; then
    print_always "  Use numbers (1 3), ranges (2-4) or a."
    return 1
  fi
  for word in $input; do
    case "$word" in
      a | A | all)
        for ((i = 1; i <= max; i++)); do
          PICKED_NUMBERS+=("$i")
        done
        ;;
      *-*)
        from="${word%-*}"
        to="${word#*-}"
        if ! [[ $from =~ ^[0-9]+$ && $to =~ ^[0-9]+$ ]] || ((from < 1 || to > max || from > to)); then
          print_always "  \"$word\" isn't a range between 1 and $max."
          return 1
        fi
        for ((i = from; i <= to; i++)); do
          PICKED_NUMBERS+=("$i")
        done
        ;;
      *)
        if ! [[ $word =~ ^[0-9]+$ ]] || ((word < 1 || word > max)); then
          print_always "  \"$word\" isn't a number between 1 and $max."
          return 1
        fi
        PICKED_NUMBERS+=("$word")
        ;;
    esac
  done
}

# Short state of a tool for the lists: installed / linked.
describe_tool_state() {
  local tool="$1" text=""
  if tool_is_installed "$tool"; then
    text="installed"
  elif set_tool_package "$tool" && [[ -z $TOOL_PACKAGE ]] && ! tool_has_hook "$tool"; then
    text="install by hand"
  fi
  # Only a tool with links (aether and vscode have none).
  if [[ -n $(list_tool_links "$tool") ]] && tool_is_linked "$tool"; then
    text="${text:+$text, }linked"
  fi
  echo "${text:--}"
}
