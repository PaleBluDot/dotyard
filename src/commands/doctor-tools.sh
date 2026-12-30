# Doctor's checks for the tools: their fields in manifest.yml, links and hooks.
#
# "doctor" checks all tools and shows only problems. "doctor <tool>" shows every
# check for one tool.

# Prints everything in manifest.yml that dotyard would skip or read wrong, one
# problem per line: the tool, a tab, and the problem.
list_manifest_problems() {
  # A part of the yq expression: keeps only names that aren't a platform.
  local keep_unknown_platforms='select(. != "arch" and . != "debian" and . != "fedora" and . != "mac" and . != "windows" and . != "linux" and . != "all")'
  # The lines are, in this order: unknown fields, priority, the platforms of
  # package: and command:, the platforms of a link, where a link goes, and
  # links: or clone: with the wrong kind of value. !!map is YAML's name for a
  # group of "key: value" lines, and !!str for a text.
  query_yaml '.tools // {} | to_entries | .[] | .key as $tool | .value as $fields | (
    ($fields // {} | keys | .[] | select(. != "priority" and . != "gui" and . != "package" and . != "command" and . != "links" and . != "clone") | $tool + "\tunknown field " + . + ":"),
    ($fields.priority | select(. != null and . != "high") | $tool + "\tpriority: " + (. | tostring) + " (only high exists)"),
    (($fields.package, $fields.command) | select(tag == "!!map") | keys | .[] | '"$keep_unknown_platforms"' | $tool + "\tunknown platform " + . + ": (arch, debian, fedora, mac, windows, linux, all)"),
    ($fields.links | select(tag == "!!map") | to_entries | .[] | .key as $source | .value | select(tag == "!!map") | keys | .[] | '"$keep_unknown_platforms"' | $tool + "\tlink " + $source + ": unknown platform " + .),
    ($fields.links | select(tag == "!!map") | to_entries | .[] | .key as $source | ((.value | select(tag == "!!str")), (.value | select(tag == "!!map") | .[] | select(. != null))) | select(test("^(\$HOME/|\$\{HOME\}/|~/|/)") | not) | $tool + "\tlink " + $source + ": dest " + . + " must start with $HOME/, ~/ or /"),
    ($fields.links | select(. != null and tag != "!!map") | $tool + "\tlinks: must be a map (path: dest), not " + (. | tag)),
    ($fields.clone | select(. != null and tag != "!!map") | $tool + "\tclone: must be a map (owner/repo: dest), not " + (. | tag)) )' 2>/dev/null
}

# Checks one tool and shows only what is wrong. --verbose also shows what was
# found.
#   $1: the tool
# Exit code: the number of problems.
check_one_tool_quickly() {
  local tool="$1" package source destination whose
  local problem_count=0 link_count=0
  if ! tool_is_used_here "$tool"; then
    log debug "$tool: not used on ${PLATFORM:-this platform}"
    return 0
  fi
  package="$(print_tool_package "$tool")"
  log debug "$tool: package=${package:-<none>} command=$(print_tool_command "$tool") hooks=$(print_tool_hooks "$tool")"

  for whose in GENERAL PERSONAL; do
    set_tool_hook "$tool" "$whose"
    # A hook that is turned off can't do any harm.
    if [[ -z $HOOK_PATH || $HOOK_STATE == off ]]; then
      continue
    fi
    check_hook_contents "$whose" "$HOOK_PATH"
    if [[ -n $HOOK_PROBLEM ]]; then
      log error "$tool: hook $(shorten_home_path "$HOOK_PATH"): $HOOK_PROBLEM"
      problem_count=$((problem_count + 1))
    fi
  done
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    log debug "$tool: link config/${source:-?} -> $(shown_destination_path "${destination:-?}")"
    if [[ -e $(config_source_path "$source") ]]; then
      continue
    fi
    # Only a warning when this machine doesn't have the tool in config.yml.
    if tool_is_in_config "$tool"; then
      log error "$tool: link source config/$source doesn't exist"
      problem_count=$((problem_count + 1))
    else
      log warn "$tool: link source config/$source doesn't exist (not in config.yml)"
    fi
  done < <(list_tool_links "$tool")
  if [[ $link_count -eq 0 ]]; then
    log debug "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
  return "$problem_count"
}

# Checks every tool in manifest.yml.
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
      log error "manifest.yml: ${problem_line%%$'\t'*}: ${problem_line#*$'\t'}"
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
  local tool="$1" problem_line package tool_command_name
  while IFS= read -r problem_line; do
    if [[ ${problem_line%%$'\t'*} == "$tool" ]]; then
      report_failed_check "manifest.yml: $tool: ${problem_line#*$'\t'}"
    fi
  done < <(list_manifest_problems || true)
  if ! tool_is_used_here "$tool"; then
    log info "$tool: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool"))"
    check_hooks_of_tool "$tool"
    return 0
  fi

  package="$(print_tool_package "$tool")"
  tool_command_name="$(print_tool_command "$tool")"
  if [[ -n $package ]]; then
    report_passed_check "$tool: package $package (${PKG_MANAGER:-no package manager}), command $tool_command_name"
  elif tool_has_hook "$tool"; then
    report_passed_check "$tool: no package here; the hook installs it, or says how (command $tool_command_name)"
  else
    report_passed_check "$tool: no package here (only checks that $tool_command_name is there)"
  fi
  check_hooks_of_tool "$tool"
  check_links_of_tool "$tool"
}

# Puts in HOOK_PROBLEM what is wrong with a hook. Empty when it is fine. Also
# looks for what check_hook_can_run leaves out: mistakes inside the file.
#   $1: whose hook: GENERAL or PERSONAL
#   $2: the path of the hook
check_hook_contents() {
  local whose="$1" hook_path="$2" platform_name
  local -a platform_names=()
  check_hook_can_run "$whose" "$hook_path"
  if [[ -n $HOOK_PROBLEM ]]; then
    return 0
  fi
  # bash -n reads the hook without running it.
  if [[ $hook_path == *.sh ]] && ! bash -n "$hook_path" 2>/dev/null; then
    HOOK_PROBLEM="it has a syntax error (bash -n $hook_path)"
    return 0
  fi
  set_hook_platforms "$hook_path"
  read -r -a platform_names <<<"$HOOK_PLATFORMS"
  for platform_name in ${platform_names[@]+"${platform_names[@]}"}; do
    if ! list_has_word "$CONF_PLATFORMS all" "$platform_name"; then
      HOOK_PROBLEM="its platforms line has an unknown name: $platform_name"
    fi
  done
}

# Checks the hooks of a tool and shows each one.
#   $1: the tool
check_hooks_of_tool() {
  local tool="$1" whose hook_path hook_state shown_path
  for whose in GENERAL PERSONAL; do
    set_tool_hook "$tool" "$whose"
    hook_path="$HOOK_PATH"
    hook_state="$HOOK_STATE"
    if [[ -z $hook_path ]]; then
      continue
    fi
    shown_path="$(shorten_home_path "$hook_path")"
    check_hook_contents "$whose" "$hook_path"
    if [[ $hook_state == off ]]; then
      log info "$tool: general hook $shown_path is $(explain_hook_state off)"
    elif [[ -n $HOOK_PROBLEM ]]; then
      report_failed_check "$tool: hook $shown_path: $HOOK_PROBLEM"
    elif [[ $hook_state != runs ]]; then
      log info "$tool: hook $shown_path is $(explain_hook_state "$hook_state")"
    elif [[ $whose == GENERAL ]]; then
      report_passed_check "$tool: general hook $shown_path"
    else
      report_passed_check "$tool: personal hook $shown_path"
    fi
  done
}

# Checks all links of a tool. A link that isn't in place is only a warning,
# because dotyard link repairs it.
#   $1: the tool
check_links_of_tool() {
  local tool="$1" source destination link_text state_text link_count=0
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    if [[ ! -e $(config_source_path "$source") ]]; then
      if tool_is_in_config "$tool"; then
        report_failed_check "$tool: link source config/$source doesn't exist"
      else
        log warn "$tool: link source config/$source doesn't exist (not in config.yml)"
      fi
      continue
    fi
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
