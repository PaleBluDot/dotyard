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

# Says whether the lists can be shown with gum.
can_use_gum() {
  [[ $GUM_IS_BROKEN != true ]] && command -v gum >/dev/null 2>&1 && has_terminal
}

# Shows a list to pick from: with gum, or as a numbered list when gum isn't there or
# doesn't work.
#   $1: the function that shows it with gum. Its exit code is gum's.
#   $2: the function that shows it with numbers. Its exit code is 1 when the user
#       wants to leave.
#   $3 and on: the arguments for both
# Exit code: 1 when the user wants to leave.
show_list() {
  local gum_function="$1" numbers_function="$2" exit_code=0
  shift 2
  if can_use_gum; then
    "$gum_function" "$@" || exit_code=$?
    case "$exit_code" in
      0) return 0 ;;
      # Escape and Ctrl-C.
      1 | 130) return 1 ;;
    esac
    GUM_IS_BROKEN=true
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

# Prints how many lines a list gets: room for all rows, but at most 25.
#   $1: the number of rows
print_gum_height() {
  local height=$(($1 + 2))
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
#   $1: the title
#   $2: the rows that are checked at the start, with commas between
#   $3 and on: the rows
# Exit code: gum's. 1 or 130 when the user cancelled.
pick_many_with_gum() {
  local title="$1" checked_rows="$2"
  shift 2
  set -- "$GUM_NOTHING_ROW" "$@"
  if gum_can_filter_checked_list; then
    # Two more lines than choose needs, for the search field and an empty line.
    gum filter --no-limit --height "$(print_gum_height $(($# + 2)))" --header "$title" \
      --placeholder "Type to filter" --indicator "▶" --indicator.foreground "$GUM_CURSOR_COLOR" \
      ${checked_rows:+--selected "$checked_rows"} -- "$@" </dev/tty 2>/dev/tty
    return
  fi
  gum choose --no-limit --height "$(print_gum_height $#)" --header "$title" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${checked_rows:+--selected "$checked_rows"} -- "$@" </dev/tty 2>/dev/tty
}

# Shows a list where one row can be picked. Prints that row.
#   $1: the title
#   $2: the row to start on, or nothing
#   $3 and on: the rows
# Exit code: gum's. 1 or 130 when the user cancelled.
pick_one_with_gum() {
  local title="$1" first_row="$2"
  shift 2
  gum choose --height "$(print_gum_height $#)" --header "$title" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${first_row:+--selected "$first_row"} -- "$@" </dev/tty 2>/dev/tty
}
