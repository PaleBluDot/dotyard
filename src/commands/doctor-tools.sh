# Doctor's checks for the tools: the user's sections in dotyard.conf, links and
# hooks. scripts/check-manifests checks the manifests that ship with dotyard.
#
# "doctor" checks all tools and shows only problems. "doctor <tool>" shows every
# check for one tool.

# Prints every value in the user's dotyard.conf that is wrong, one problem per
# line: the tool, a tab, and the problem.
list_manifest_problems() {
  local line_number tool section platform key value
  if [[ ! -f $DOTYARD_CONF_FILE ]]; then
    return 0
  fi
  while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
    if [[ -n $tool ]] && ! tool_name_is_valid "$tool"; then
      printf '%s\t%s\n' "$tool" "invalid tool name (use letters, numbers, ., _ or -)"
    elif [[ -n $tool && -n $key ]]; then
      explain_wrong_value "$tool" "$section" "$key" "$value"
    fi
  done < <(read_conf_file "$DOTYARD_CONF_FILE" settings 2>/dev/null || true)
}

# Prints what is wrong with one value in dotyard.conf, for list_manifest_problems.
# Nothing when it is fine.
#   $1: the tool
#   $2: the section
#   $3: the key
#   $4: the value
explain_wrong_value() {
  local tool="$1" section="$2" key="$3" value="$4" platform_name
  case "$section:$key" in
    tool:platforms)
      for platform_name in $value; do
        if ! list_has_word "$CONF_PLATFORMS" "$platform_name"; then
          printf '%s\t%s\n' "$tool" "platforms: unknown platform $platform_name"
        fi
      done
      ;;
    tool:priority)
      if [[ $value != high ]]; then
        printf '%s\t%s\n' "$tool" "priority: $value (only high exists)"
      fi
      ;;
    link:* | clone:*)
      case "$value" in
        # In single quotes, because the file has these characters literally.
        '$HOME/'?* | '~/'?* | /?*) ;;
        *) printf '%s\t%s\n' "$tool" "$section $key: $value must start with ~/, \$HOME/ or /" ;;
      esac
      if [[ $section == link ]]; then
        # A manifest can't know which files the user has, but the user does.
        set_source_of_link "$tool" "$key"
        if [[ ! -e $(config_source_path "$LINK_SOURCE") ]]; then
          printf '%s\t%s\n' "$tool" "link $key: config/$LINK_SOURCE doesn't exist"
        fi
      fi
      ;;
  esac
}

# Checks one tool and shows only what is wrong. --verbose also shows what was
# found.
#   $1: the tool
# Exit code: the number of problems.
check_one_tool_quickly() {
  local tool="$1" hook_path="$HOOKS_DIR/$1.sh" package hook_note="" source destination
  local problem_count=0 link_count=0
  if ! tool_is_used_here "$tool"; then
    log debug "$tool: not used on ${PLATFORM:-this platform}"
    return 0
  fi
  package="$(print_tool_package "$tool")"
  if tool_has_hook "$tool"; then
    hook_note=" hook=hooks/$tool.sh"
  fi
  log debug "$tool: package=${package:-<none>} command=$(print_tool_command "$tool")$hook_note"

  # bash -n reads the hook without running it.
  if [[ -f $hook_path ]] && ! bash -n "$hook_path" 2>/dev/null; then
    log error "$tool: hooks/$tool.sh has a syntax error (bash -n $hook_path)"
    problem_count=$((problem_count + 1))
  fi
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    log debug "$tool: link config/$source -> $(shown_destination_path "$destination")"
  done < <(list_tool_links "$tool")
  if [[ $link_count -eq 0 ]]; then
    log debug "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
  return "$problem_count"
}

# Checks every tool.
check_all_tools() {
  local tool manifest_problems problem_line tool_count=0 unused_count=0 problem_count=0
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  manifest_problems="$(list_manifest_problems)" || manifest_problems=""
  while IFS= read -r problem_line; do
    if [[ -n $problem_line ]]; then
      problem_count=$((problem_count + 1))
      # The tool is before the tab, the problem after it.
      log error "dotyard.conf: ${problem_line%%$'\t'*}: ${problem_line#*$'\t'}"
    fi
  done <<<"$manifest_problems"

  while IFS= read -r tool; do
    tool_count=$((tool_count + 1))
    if ! tool_is_used_here "$tool"; then
      unused_count=$((unused_count + 1))
    fi
    if ! check_one_tool_quickly "$tool"; then
      problem_count=$((problem_count + 1))
    fi
  done < <(list_manifest_tools)

  if [[ $problem_count -gt 0 ]]; then
    report_failed_check "tools: $problem_count problem(s) in $tool_count tools on ${PLATFORM:-this platform}"
  else
    report_passed_check "tools: all $tool_count resolve on ${PLATFORM:-this platform} ($((tool_count - unused_count)) used here)"
  fi
}

# Checks one tool and shows every check.
#   $1: the tool
check_one_tool_in_detail() {
  local tool="$1" problem_line tool_command_name
  while IFS= read -r problem_line; do
    if [[ ${problem_line%%$'\t'*} == "$tool" ]]; then
      report_failed_check "dotyard.conf: $tool: ${problem_line#*$'\t'}"
    fi
  done < <(list_manifest_problems || true)
  if ! tool_is_used_here "$tool"; then
    log info "$tool: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool"))"
    return 0
  fi

  tool_command_name="$(print_tool_command "$tool")"
  set_tool_package "$tool"
  if [[ -n $TOOL_PACKAGE ]]; then
    report_passed_check "$tool: package $TOOL_PACKAGE ($TOOL_PACKAGE_MANAGER), command $tool_command_name"
  elif tool_has_hook "$tool"; then
    report_passed_check "$tool: no package here; the hook installs it, or says how (command $tool_command_name)"
  else
    report_passed_check "$tool: no package here (only checks that $tool_command_name is there)"
  fi
  check_hook_of_tool "$tool"
  check_links_of_tool "$tool"
}

# Checks that the hook of a tool, when it has one, is valid Bash.
#   $1: the tool
check_hook_of_tool() {
  local tool="$1" hook_path="$HOOKS_DIR/$1.sh"
  if [[ ! -f $hook_path ]]; then
    return 0
  fi
  if bash -n "$hook_path" 2>/dev/null; then
    report_passed_check "$tool: hooks/$tool.sh is valid bash"
  else
    report_failed_check "$tool: hooks/$tool.sh has a syntax error (bash -n $hook_path)"
  fi
}

# Checks all links of a tool. A link that isn't in place is only a warning,
# because dotyard link repairs it.
#   $1: the tool
check_links_of_tool() {
  local tool="$1" source destination link_text state_text link_count=0
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    set_link_state "$source" "$destination"
    link_text="$tool: config/$source -> $(shown_destination_path "${destination:-?}")"
    state_text="$(describe_link_state "$LINK_STATE" "$(full_destination_path "$destination")")"
    if link_state_is_good "$LINK_STATE"; then
      report_passed_check "$link_text ($state_text)"
    elif tool_is_in_config "$tool"; then
      log warn "$link_text: $state_text (dotyard link $tool fixes it)"
    else
      log info "$link_text: $state_text (not in config.yml)"
    fi
  done < <(list_tool_links "$tool")
  if [[ $link_count -eq 0 ]]; then
    log info "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
}
