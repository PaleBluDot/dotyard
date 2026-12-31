# The [[tool]] section of a manifest: what a tool is, and where it works.

# Checks one line of [[tool]].
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_tool() {
  case "$LINE_KEY" in
    platforms) find_platform_mistake ;;
    priority)
      if [[ $LINE_VALUE != high ]]; then
        LINE_MISTAKE="priority: only high exists"
      fi
      ;;
    gui)
      if [[ $LINE_VALUE != true ]]; then
        LINE_MISTAKE="gui must be true, or left out"
      fi
      ;;
    command) find_command_name_mistake ;;
    *) set_unknown_key_mistake "$1" "platforms priority gui command" ;;
  esac
}

# Looks for platforms that don't exist in LINE_VALUE. Sets LINE_MISTAKE when there
# are any.
find_platform_mistake() {
  local platform_name unknown_platforms=""
  local -a platform_names
  # One array item per word. "read" leaves a * as it is; without it, Bash would
  # turn that into file names.
  read -r -a platform_names <<<"$LINE_VALUE"
  for platform_name in "${platform_names[@]}"; do
    if ! list_has_word "$CONF_PLATFORMS" "$platform_name"; then
      unknown_platforms+=" $platform_name"
    fi
  done
  if [[ -n $unknown_platforms ]]; then
    LINE_MISTAKE="unknown platform:$unknown_platforms"
  fi
}
