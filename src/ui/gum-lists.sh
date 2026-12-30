# Shows lists to pick from with gum, when it is installed.
#
# Without gum, the screens fall back to numbered lists.

# With gum (and a terminal), the interactive screens are checkbox lists;
# gum shows its keys under the list (they differ between versions).
# Without it, the numbered screens below. Only options every gum version here has (Debian 0.14).
can_use_gum() {
  command -v gum >/dev/null 2>&1 && { true </dev/tty; } 2>/dev/null
}

# One list row: name, then its state ("installed + linked": no commas,
# gum's --selected takes a comma-separated list of rows).
GUM_NAME_WIDTH=4
# The row under the cursor: a ▶ and the terminal's bright yellow (ANSI 11,
# from the theme's palette), easier to see than gum's default pink >.
GUM_CURSOR_COLOR=11
print_gum_row() {
  local text
  text="$(describe_tool_state "$1")"
  printf '%-*s  %s%s' "$GUM_NAME_WIDTH" "$1" "${text//, / + }" "${2:+  ($2)}"
}

# gum choose --no-limit: header, the rows to start checked (comma-
# separated), then the rows. Prints the checked rows; returns non-zero
# when cancelled (Esc, Ctrl+C).
pick_many_with_gum() {
  local header="$1" checked="$2" height
  shift 2
  height=$(($# + 2))
  if [[ $height -gt 25 ]]; then
    height=25
  fi
  gum choose --no-limit --height "$height" --header "$header" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${checked:+--selected "$checked"} -- "$@" </dev/tty
}

# gum choose, one row: header, the row to start on, then the rows.
pick_one_with_gum() {
  local header="$1" start="$2" height
  shift 2
  height=$(($# + 2))
  if [[ $height -gt 25 ]]; then
    height=25
  fi
  gum choose --height "$height" --header "$header" \
    --cursor "▶ " --cursor.foreground "$GUM_CURSOR_COLOR" \
    ${start:+--selected "$start"} -- "$@" </dev/tty
}
