# Doctor's checks for the tools: the user's sections in dotyard.conf, links and
# hooks. scripts/check-manifests checks the manifests that ship with dotyard.
#
# "doctor" checks all tools and shows only problems. "doctor <tool>" shows every
# check for one tool.

# Prints what is wrong with the sections for a tool in dotyard.conf, apart from
# mistakes in the file: report_config_mistakes shows those. One problem per line: the
# tool, a tab, and the problem.
list_manifest_problems() {
  local line_number tool section platform key value
  while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
    # report_wrong_tool_names_in_config has shown the names that no tool can have.
    if [[ -z $tool ]] || ! name_can_be_a_tool "$tool"; then
      continue
    fi
    if [[ $section == link && -n $key ]]; then
      # A manifest can't know which files the user has, but the user does.
      set_source_of_link "$tool" "$key"
      if [[ ! -e $(config_source_path "$LINK_SOURCE") ]]; then
        printf '%s\t%s\n' "$tool" "link $key: config/$LINK_SOURCE doesn't exist"
      fi
    fi
  done <<<"$MACHINE_CONFIG_LINES"
}

# Checks one tool and shows only what is wrong. --verbose also shows what was
# found.
#   $1: the tool
# Exit code: the number of problems.
check_one_tool_quickly() {
  local tool="$1" package hook_note="" source destination
  local problem_count=0 link_count=0
  # First, also for a hook that isn't for this platform: a wrong name in its
  # platforms line can be the reason that the tool isn't used here.
  set_tool_hook "$tool"
  if [[ -n $HOOK_PATH ]]; then
    hook_note=" hook=$(shorten_home_path "$HOOK_PATH")"
    check_hook_contents "$HOOK_PATH"
    if [[ -n $HOOK_PROBLEM ]]; then
      log error "$tool: hook $(shorten_home_path "$HOOK_PATH"): $HOOK_PROBLEM"
      problem_count=$((problem_count + 1))
    fi
  fi
  if ! tool_is_used_here "$tool"; then
    log debug "$tool: not used on ${PLATFORM:-this platform}"
    return "$problem_count"
  fi
  package="$(print_tool_package "$tool")"
  log debug "$tool: package=${package:-<none>} command=$(print_tool_command "$tool")$hook_note"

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
    check_hook_of_tool "$tool"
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

# Puts in HOOK_PROBLEM what is wrong with a hook. Empty when it is fine. Also
# looks for what check_hook_can_run leaves out: mistakes inside the file.
#   $1: the path of the hook
check_hook_contents() {
  local hook_path="$1" platform_name
  local -a platform_names=()
  check_hook_can_run "$hook_path"
  if [[ -n $HOOK_PROBLEM ]]; then
    return 0
  fi
  # bash -n reads the hook without running it.
  if [[ $hook_path == *.sh ]] && ! bash -n "$hook_path" 2>/dev/null; then
    HOOK_PROBLEM="it has a syntax error (bash -n $hook_path)"
    return 0
  fi
  if set_hook_header_value platforms "$hook_path"; then
    read -r -a platform_names <<<"$HOOK_HEADER_VALUE"
  fi
  for platform_name in ${platform_names[@]+"${platform_names[@]}"}; do
    if ! list_has_word "$CONF_PLATFORMS all" "$platform_name"; then
      HOOK_PROBLEM="its platforms line has an unknown name: $platform_name"
    fi
  done
  if set_hook_header_value run "$hook_path" && [[ $HOOK_HEADER_VALUE != last ]]; then
    HOOK_PROBLEM="its run line can only say last, not: $HOOK_HEADER_VALUE"
  fi
}

# Checks the hook of a tool, when it has one, and shows it.
#   $1: the tool
check_hook_of_tool() {
  local tool="$1" shown_path
  set_tool_hook "$tool"
  if [[ -z $HOOK_PATH ]]; then
    return 0
  fi
  shown_path="$(shorten_home_path "$HOOK_PATH")"
  check_hook_contents "$HOOK_PATH"
  if [[ -n $HOOK_PROBLEM ]]; then
    report_failed_check "$tool: hook $shown_path: $HOOK_PROBLEM"
  elif ! tool_has_hook "$tool"; then
    log info "$tool: hook $shown_path is not for ${PLATFORM:-this platform}"
  else
    report_passed_check "$tool: hook $shown_path"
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
      log info "$link_text: $state_text (not in dotyard.conf)"
    fi
  done < <(list_tool_links "$tool")
  if [[ $link_count -eq 0 ]]; then
    log info "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
}
