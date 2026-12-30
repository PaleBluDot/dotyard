# The [[required]] and [[tools]] sections of dotyard.conf: one tool name on each line.

# Checks one line of [[required]].
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_required() {
  find_tool_name_mistake "$1"
}

# Checks one line of [[tools]].
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_tools() {
  find_tool_name_mistake "$1"
}

# Looks for anything else than one tool name on a line. Sets LINE_MISTAKE when there
# is.
# Argument 1: the section in brackets, for the message.
find_tool_name_mistake() {
  if [[ $LINE_KEY == *[[:space:]]"#"* ]]; then
    LINE_MISTAKE="a comment needs its own line, not one after a tool name"
  elif [[ $LINE_KIND != name || $LINE_KEY == *[[:space:]]* ]]; then
    LINE_MISTAKE="$1 takes one tool name on each line, and nothing else"
  fi
}
