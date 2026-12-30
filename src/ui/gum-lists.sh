# Shows lists to pick from with gum, when it is installed.
#
# gum is a program that draws lists with checkboxes. Without it, the screens
# show numbered lists. Debian has an old one, 0.14, so everything here has to work
# with that version too.

# How wide the column with names is in a list. Set by set_gum_name_width.
GUM_NAME_WIDTH=4

# The colour of the row under the cursor: 11 is the terminal's bright yellow,
# which is easier to see than gum's own pink.
GUM_CURSOR_COLOR=11

# The first row of a list where any number of rows can be checked. When nothing is
# checked, Enter picks the row under the cursor. The cursor starts on this row, so
# Enter then picks nothing, instead of the first tool.
GUM_NOTHING_ROW="(none of these)"

# true once gum failed in this run. The lists are numbered ones from then on.
GUM_IS_BROKEN=false

# This file is there once setup has asked whether to install gum. It isn't asked
# again, also not after a no or when installing failed.
GUM_QUESTION_FILE="$LOG_DIR/asked-to-install-gum"

# true when this run installed gum. The message after leaving setup says so.
GUM_WAS_INSTALLED=false

# Says whether the lists can be shown with gum. TERM=dumb is a terminal that can't
# draw: gum's codes would show there as text.
can_use_gum() {
  [[ $GUM_IS_BROKEN != true && ${TERM:-dumb} != dumb ]] && command -v gum >/dev/null 2>&1 && has_terminal
}

# Asks once whether to install gum, when it is missing and the system's package
# manager has it. Without gum the lists have numbers, so nothing here stops the run.
offer_to_install_gum() {
  if [[ $DRY_RUN == true || -e $GUM_QUESTION_FILE || ${TERM:-dumb} == dumb ]] ||
    command -v gum >/dev/null 2>&1 || ! has_terminal; then
    return 0
  fi
  case "$PKG_MANAGER" in
    pacman | apt | dnf | brew) ;;
    # The others have it under another name, or not at all.
    *) return 0 ;;
  esac
  if [[ -z $(print_available_version "$PKG_MANAGER" gum) ]]; then
    return 0
  fi
  SETUP_ASKS_QUESTIONS=true
  if ask_yes_or_no "Install gum for nicer lists?" yes; then
    SETUP_ASKS_QUESTIONS=false
    # Before installing: it isn't asked again when that fails either.
    remember_gum_question
    install_gum
  else
    SETUP_ASKS_QUESTIONS=false
    remember_gum_question
  fi
}

# Makes GUM_QUESTION_FILE. When that isn't possible, setup asks again next time.
remember_gum_question() {
  mkdir -p "$LOG_DIR" 2>/dev/null && touch "$GUM_QUESTION_FILE" 2>/dev/null || true
}

# Installs gum with the system's package manager. When that fails, it only says so.
install_gum() {
  if [[ $EUID -ne 0 ]] && package_manager_uses_root "$PKG_MANAGER"; then
    if ! command -v sudo >/dev/null 2>&1 || ! ask_sudo_password_because "gum: a package to install"; then
      log warn "gum needs root, and sudo isn't installed or was refused; the lists have numbers"
      return 0
    fi
  fi
  print_on_terminal "Installing gum..."
  if ! run_package_manager install "$PKG_MANAGER" gum; then
    log warn "couldn't install gum; the lists have numbers"
    return 0
  fi
  # Bash remembers which commands aren't there. Forget that.
  hash -r
  # When gum is also a tool in the dotfiles repo, unlink may remove the package.
  remember_package gum "$PKG_MANAGER" gum
  GUM_WAS_INSTALLED=true
}

# Shows a list to pick from: with gum, or as a numbered list when gum isn't there or
# doesn't work.
#   $1: the function that shows it with gum. Its exit code is gum's.
#   $2: the function that shows it with numbers. Its exit code is 1 when the user
#       wants to leave.
#   $3 and on: the arguments for both
# Exit code: 1 when the user wants to leave. Ctrl-C stops the run with exit code 130,
# as it does at every other question.
show_list() {
  local gum_function="$1" numbers_function="$2" exit_code=0
  shift 2
  if can_use_gum; then
    "$gum_function" "$@" || exit_code=$?
    case "$exit_code" in
      0) return 0 ;;
      # Escape. gum then prints "nothing selected". This erases that line, because
      # the caller says what it means.
      1)
        printf '\033[1A\r\033[K' >/dev/tty
        return 1
        ;;
      # Ctrl-C.
      130)
        # On the setup screen log_run_end says it.
        if [[ $SETUP_ASKS_QUESTIONS != true ]]; then
          print_always "Cancelled; nothing changed."
        fi
        exit 130
        ;;
    esac
    GUM_IS_BROKEN=true
    # A gum that crashes prints a long list of its own code, such as gum 2.0.2 after
    # Tab in a list where nothing matches. Clear the screen, so that the user sees the
    # line below and the numbered list.
    if [[ -t 1 ]]; then
      printf '\033[H\033[J' >/dev/tty
    fi
    log warn "gum doesn't work here (exit code $exit_code), so the lists have numbers"
  fi
  "$numbers_function" "$@"
}

# Makes the column with names as wide as the longest one.
#   $@: the names
set_gum_name_width() {
  local name
  GUM_NAME_WIDTH=4
  for name in "$@"; do
    if [[ ${#name} -gt $GUM_NAME_WIDTH ]]; then
      GUM_NAME_WIDTH=${#name}
    fi
  done
}

# Prints the row of a tool: its name and its state.
#   $1: the tool
#   $2: its state, as describe_tool_state prints it
#   $3: a text to put after it (optional)
print_gum_row() {
  # " + " instead of a comma, because gum's --selected has commas between rows.
  printf '%-*s  %s%s' "$GUM_NAME_WIDTH" "$1" "${2//, / + }" "${3:+  ($3)}"
}

# Prints how many lines a list gets: room for all rows and the two lines above them,
# but at most 25.
#   $1: the number of rows
print_gum_height() {
  local height=$(($1 + 3))
  if [[ $height -gt 25 ]]; then
    height=25
  fi
  echo "$height"
}

# Says whether gum can filter a list while the user types, and start with some
# rows checked. The old version in Debian can't do both.
gum_can_filter_checked_list() {
  [[ $(gum filter --help 2>&1 || true) == *--selected=* ]]
}

# Shows a list where any number of rows can be checked. Prints the checked rows,
# and maybe GUM_NOTHING_ROW, which is no row of the caller. With a new enough gum,
# typing filters the list. gum draws on stderr, and that has to be the terminal.
#
# Once a row is checked, gum leaves out the row under the cursor: typing a name and
# then Enter doesn't pick it. gum doesn't tell, so the caller has to say what was
# picked.
#   $1: the title. The line with the keys comes above it, and both have to fit in a
#       window of 40 columns.
#   $2: the rows that are checked at the start, with commas between
#   $3 and on: the rows
# Exit code: gum's. 1 or 130 when the user cancelled.
pick_many_with_gum() {
  local title="$1" checked_rows="$2"
  shift 2
  set -- "$GUM_NOTHING_ROW" "$@"
  if gum_can_filter_checked_list; then
    # Two more lines than choose needs, for the search field and an empty line.
    gum filter --no-limit --height "$(print_gum_height $(($# + 2)))" --header "Tab on/off, Enter done, Ctrl-C leaves"$'\n'"$title" \
      --placeholder "Type to filter" --indicator "▶" --indicator.foreground "$GUM_CURSOR_COLOR" \
      ${checked_rows:+--selected "$checked_rows"} -- "$@" </dev/tty 2>/dev/tty
    return
  fi
  # The old gum has no Tab here.
  gum choose --no-limit --height "$(print_gum_height $#)" --header "x on/off, Enter done, Ctrl-C leaves"$'\n'"$title" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${checked_rows:+--selected "$checked_rows"} -- "$@" </dev/tty 2>/dev/tty
}

# Shows a list where one row can be picked. Prints that row.
#   $1: the title, which comes under the line with the keys
#   $2: the row to start on, or nothing
#   $3 and on: the rows
# Exit code: gum's. 1 or 130 when the user cancelled.
pick_one_with_gum() {
  local title="$1" first_row="$2"
  shift 2
  gum choose --height "$(print_gum_height $#)" --header "Enter picks, Ctrl-C leaves"$'\n'"$title" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${first_row:+--selected "$first_row"} -- "$@" </dev/tty 2>/dev/tty
}
