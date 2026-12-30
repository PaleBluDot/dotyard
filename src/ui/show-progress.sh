# Shows how far the setup screen is: which tool, and how many of how many.
#
# On a terminal that is one line with a bar, which each tool's result replaces.
# Everywhere else, and when the line doesn't fit in the window, every step is a plain
# line that stays.

# true while the line with the bar is on the screen.
PROGRESS_LINE_IS_SHOWN=false

# Says whether a line can be drawn and replaced: only on a terminal that knows
# how to, and not when the user doesn't want colours. With --verbose other output
# would run through it.
can_draw_progress_line() {
  [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} && $NO_COLOR_FLAG != true && $VERBOSE != true ]]
}

# Shows which tool is being handled now.
#   $1: its number in this run
#   $2: how many tools there are
#   $3: the tool
show_progress() {
  local position="$1" tool_count="$2" tool="$3" bar_width=20 done_width bar_done bar_left progress_line
  # The bar shows the tools that are done, so not this one yet.
  done_width=$(((position - 1) * bar_width / tool_count))
  # Two texts of spaces, which then become the two parts of the bar.
  printf -v bar_done '%*s' "$done_width" ""
  printf -v bar_left '%*s' "$((bar_width - done_width))" ""
  progress_line="  [${bar_done// /#}${bar_left// /-}] $position/$tool_count $tool ..."
  # A line that goes on on the next row can't be erased.
  if ! can_draw_progress_line || [[ ${#progress_line} -ge $(print_terminal_width) ]]; then
    print_always "  [$position/$tool_count] $tool ..."
    return 0
  fi
  printf '%s' "$progress_line"
  PROGRESS_LINE_IS_SHOWN=true
}

# Says which packages are being installed in one go. It is a plain line that stays: it can
# take minutes before the first tool has a line of its own.
#   $1: the package manager
#   $2 and on: the packages
show_packages_being_installed() {
  local manager="$1" message
  shift
  message="$# packages with $manager in one go, this can take a few minutes: $*"
  if [[ $QUIET != true ]]; then
    log info "installing $message"
  elif [[ $DRY_RUN == true ]]; then
    print_always "  Test: $# packages with $manager in one go: $*"
  else
    print_always "  Installing $message"
  fi
}

# Takes the line with the bar off the screen, so that something else can be
# printed there. Does nothing when there is none.
clear_progress_line() {
  if [[ $PROGRESS_LINE_IS_SHOWN == true ]]; then
    PROGRESS_LINE_IS_SHOWN=false
    # Back to the start of the line, and erase it. On the terminal itself: a warning
    # can come from inside a $(...), which would catch what goes to stdout.
    printf '\r\033[K' >/dev/tty
  fi
}
