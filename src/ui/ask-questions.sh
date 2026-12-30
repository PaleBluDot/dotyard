# Asks questions on the terminal and reads the answers.
#
# confirm asks yes or no, _ask reads a line, and _parse_picks turns an answer
# like "1 3-5" into picks. _state_text is the short state shown next to a tool.

# Ask yes/no on the terminal. /dev/tty works even under curl | bash, where
# stdin is the script itself. No terminal = no.
confirm() {
  local question="$1" answer=""
  if ! { true </dev/tty; } 2>/dev/null; then
    log warn "no terminal to ask \"$question\"; treating it as no"
    return 1
  fi
  printf '%s [y/N] ' "$question" >/dev/tty
  read -r answer </dev/tty || true
  _log_to_file "INFO" "asked: $question -> ${answer:-<no answer>}"
  case "$answer" in
    y | Y | yes | Yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

ANSWER=""

# Interactive mode reads answers from the terminal.
_require_tty() {
  if ! { true </dev/tty; } 2>/dev/null; then
    log error "interactive mode needs a terminal; name tools instead, e.g. dotyard link nvim"
    exit 1
  fi
}

# Show a prompt and read one line from the terminal into ANSWER.
_ask() {
  printf '%s' "$1" >/dev/tty
  ANSWER=""
  read -r ANSWER </dev/tty || true
  _log_to_file "INFO" "asked: $1-> ${ANSWER:-<Enter>}"
}

# Turn picks like "1 3 5-7" or "a" into numbers between 1 and max, in
# PICKS. Returns 1, with a message, when something isn't a valid pick.
PICKS=()
_parse_picks() {
  local input="${1//,/ }" max="$2" word from to i
  PICKS=()
  # Only digits, letters, spaces and dashes: keeps * and ? from being
  # expanded as file names when $input is split into words below.
  if [[ $input == *[!0-9A-Za-z\ -]* ]]; then
    ui "  Use numbers (1 3), ranges (2-4) or a."
    return 1
  fi
  for word in $input; do
    case "$word" in
      a | A | all)
        for ((i = 1; i <= max; i++)); do
          PICKS+=("$i")
        done
        ;;
      *-*)
        from="${word%-*}"
        to="${word#*-}"
        if ! [[ $from =~ ^[0-9]+$ && $to =~ ^[0-9]+$ ]] || ((from < 1 || to > max || from > to)); then
          ui "  \"$word\" isn't a range between 1 and $max."
          return 1
        fi
        for ((i = from; i <= to; i++)); do
          PICKS+=("$i")
        done
        ;;
      *)
        if ! [[ $word =~ ^[0-9]+$ ]] || ((word < 1 || word > max)); then
          ui "  \"$word\" isn't a number between 1 and $max."
          return 1
        fi
        PICKS+=("$word")
        ;;
    esac
  done
}

# Short state of a tool for the lists: installed / linked.
_state_text() {
  local tool="$1" text=""
  if _tool_is_installed "$tool"; then
    text="installed"
  elif _tool_package_get "$tool" && [[ -z $TOOL_PACKAGE ]] && ! _tool_has_hook "$tool"; then
    text="install by hand"
  fi
  # Only a tool with links (aether and vscode have none).
  if [[ -n $(tool_links "$tool") ]] && _tool_is_linked "$tool"; then
    text="${text:+$text, }linked"
  fi
  echo "${text:--}"
}
