# Keeps link and update short when a tool didn't need anything.
#
# While one tool is handled, its success messages are held back. As soon as
# something else has to be shown, they are printed first, so nothing is lost.
# When nothing changed, the tool gets one short line instead.

# true while success messages are held back.
HOLDING_SUCCESS_MESSAGES=false

# The messages held back so far, each ending in a newline.
HELD_SUCCESS_MESSAGES=""

# How wide the column with tool names is. 0 = not measured yet.
TOOL_NAME_WIDTH=0

# Starts holding back the success messages of the next tool. Not with
# --verbose, which shows everything, and not on the quiet screens, which print
# their own line for each tool.
hold_success_messages() {
  HELD_SUCCESS_MESSAGES=""
  HOLDING_SUCCESS_MESSAGES=false
  if [[ $VERBOSE != true && $QUIET != true ]]; then
    HOLDING_SUCCESS_MESSAGES=true
  fi
}

# Prints the held messages, and stops holding.
show_held_messages() {
  if [[ $HOLDING_SUCCESS_MESSAGES == true ]]; then
    HOLDING_SUCCESS_MESSAGES=false
    printf '%s' "$HELD_SUCCESS_MESSAGES"
    HELD_SUCCESS_MESSAGES=""
  fi
}

# Ends one tool. When something changed, prints the held messages. Otherwise
# drops them and prints one line, such as "bat  installed, linked".
#   $1: the tool
finish_held_messages() {
  local tool="$1" line
  if [[ $HOLDING_SUCCESS_MESSAGES != true ]]; then
    return 0
  fi
  if [[ $SOMETHING_CHANGED == true ]]; then
    show_held_messages
    return 0
  fi
  HOLDING_SUCCESS_MESSAGES=false
  HELD_SUCCESS_MESSAGES=""
  measure_tool_names
  printf -v line '  %-*s  %s' "$TOOL_NAME_WIDTH" "$tool" "$(describe_tool_state "$tool")"
  print_result "$line"
}

# Sets TOOL_NAME_WIDTH to the length of the longest name in SELECTED_TOOLS.
# Measures only once per run.
measure_tool_names() {
  local tool
  if [[ $TOOL_NAME_WIDTH -gt 0 ]]; then
    return 0
  fi
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    if [[ ${#tool} -gt $TOOL_NAME_WIDTH ]]; then
      TOOL_NAME_WIDTH=${#tool}
    fi
  done
}
