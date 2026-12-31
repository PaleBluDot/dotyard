# Doctor's checks for the tools: the user's sections in dotyard.conf, packages, links
# and hooks. scripts/check-manifests checks the manifests that ship with dotyard.
#
# "doctor" checks all tools and shows only problems. "doctor <tool>" shows every
# check for one tool. Only the package and links of a tool in dotyard.conf can be a
# problem: the other tools don't have to be here.

# Prints what is wrong with the sections for a tool in dotyard.conf, apart from
# mistakes in the file: check_config_mistakes shows those. One problem per line: the
# tool, a tab, and the problem.
list_manifest_problems() {
  local line_number tool section platform key value
  while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
    # check_tool_names_in_config has shown the names that no tool can have.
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

# Shows something about a tool that is fine. When all tools are checked, only --verbose
# shows it.
#   $1: the message
show_tool_detail() {
  if [[ -n $DOCTOR_TOOL ]]; then
    report_passed_check "$1"
  else
    log debug "$1"
  fi
}

# Checks every tool.
check_all_tools() {
  local tool manifest_problems problem_line tool_count=0 used_count=0 failed_checks_before="$FAILED_CHECKS"
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  manifest_problems="$(list_manifest_problems)" || manifest_problems=""
  while IFS= read -r problem_line; do
    if [[ -n $problem_line ]]; then
      # The tool is before the tab, the problem after it.
      report_failed_check "dotyard.conf: ${problem_line%%$'\t'*}: ${problem_line#*$'\t'}"
    fi
  done <<<"$manifest_problems"

  while IFS= read -r tool; do
    tool_count=$((tool_count + 1))
    if tool_is_used_here "$tool"; then
      used_count=$((used_count + 1))
    fi
    check_tool "$tool"
  done < <(list_manifest_tools)
  if [[ $CONFIG_HAS_MISTAKES == true ]]; then
    log info "tools: not checked until dotyard.conf is right"
  elif [[ $FAILED_CHECKS -eq $failed_checks_before && $CONFIG_IS_NOT_LINKED != true ]]; then
    report_passed_check "tools: no problems in $tool_count tools ($used_count used on ${PLATFORM:-this platform})"
  fi
}

# Stops the run with exit code 2 when the tool on the command line isn't one.
check_tool_exists() {
  if [[ $MANIFEST_IS_VALID == true ]] && ! tool_exists "$DOCTOR_TOOL"; then
    log error "unknown tool: $DOCTOR_TOOL (tools: $(join_manifest_tool_names))"
    exit 2
  fi
}

# Checks the tool on the command line.
check_named_tool() {
  local problem_line
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  while IFS= read -r problem_line; do
    if [[ ${problem_line%%$'\t'*} == "$DOCTOR_TOOL" ]]; then
      report_failed_check "dotyard.conf: $DOCTOR_TOOL: ${problem_line#*$'\t'}"
    fi
  done < <(list_manifest_problems || true)
  if ! tool_is_used_here "$DOCTOR_TOOL"; then
    log info "$DOCTOR_TOOL: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$DOCTOR_TOOL"))"
  fi
  check_tool "$DOCTOR_TOOL"
}

# Checks the package, the hook and the links of one tool.
#   $1: the tool
check_tool() {
  local tool="$1" source destination no_config_problem link_count=0
  if ! tool_is_used_here "$tool"; then
    # A wrong name in the platforms line of the hook can be the reason.
    check_hook_of_tool "$tool"
    return 0
  fi
  check_hook_of_tool "$tool"
  if [[ $CONFIG_HAS_MISTAKES == true ]]; then
    if [[ -n $DOCTOR_TOOL ]]; then
      log info "$tool: not checked until dotyard.conf is right"
    fi
    return 0
  fi
  # Looking up a package takes time, and nobody would see the answer for this tool.
  if [[ -z $DOCTOR_TOOL && $VERBOSE != true ]] && ! tool_has_to_be_complete "$tool"; then
    return 0
  fi
  check_package_of_tool "$tool"
  # The user first has to choose whether this tool stays.
  if [[ $TOOL_WAS_REMOVED == true ]]; then
    return 0
  fi
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    check_link "$tool" "$source" "$destination"
  done < <(list_tool_links "$tool")
  if [[ $link_count -gt 0 ]]; then
    return 0
  fi
  no_config_problem="$(print_no_config_found_problem "$tool")"
  if [[ -n $no_config_problem ]]; then
    log warn "$no_config_problem"
    CONFIG_IS_NOT_LINKED=true
  else
    show_tool_detail "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
}

# Says whether a tool has to be complete on this machine: it is in dotyard.conf, and
# that file is there and has no mistakes.
#   $1: the tool
tool_has_to_be_complete() {
  # Without the file, the lists can come from an older config that isn't taken over yet.
  [[ -f $DOTYARD_CONFIG && $CONFIG_HAS_MISTAKES != true ]] && tool_is_in_config "$1"
}

# ─── The package ────────────────────────────────────────────────────────

# true when the tool that check_package_of_tool checked was removed without dotyard.
TOOL_WAS_REMOVED=false

# Checks that a tool is installed. One that dotyard can't install is only a warning, as
# in dotyard link.
#   $1: the tool
# Sets: TOOL_WAS_REMOVED.
check_package_of_tool() {
  local tool="$1" is_installed=false tool_command_name package_text
  TOOL_WAS_REMOVED=false
  # This also sets TOOL_PACKAGE and TOOL_PACKAGE_MANAGER.
  if tool_is_installed "$tool"; then
    is_installed=true
  fi
  tool_command_name="$(print_tool_command "$tool")"
  package_text="package $TOOL_PACKAGE ($TOOL_PACKAGE_MANAGER), command $tool_command_name"
  if [[ -z $TOOL_PACKAGE ]]; then
    package_text="no package here, command $tool_command_name"
  fi

  if [[ $is_installed == true ]]; then
    show_tool_detail "$tool: $package_text"
  elif ! tool_has_to_be_complete "$tool"; then
    show_tool_detail "$tool: $package_text; not installed, not in dotyard.conf"
  elif [[ -z $TOOL_PACKAGE ]] && tool_has_hook "$tool"; then
    show_tool_detail "$tool: no package here; the hook installs it, or says how (command $tool_command_name)"
  elif [[ -z $TOOL_PACKAGE ]]; then
    log warn "$tool: $tool_command_name isn't installed, and dotyard has no package for it on ${PLATFORM:-this platform}; install it yourself"
  # No installed tools given: this one isn't, and the answer for the others isn't used.
  elif is_line_in_list "$tool" "$(list_tools_removed_outside_dotyard "")"; then
    TOOL_WAS_REMOVED=true
    report_failed_check "$tool: removed without dotyard; to install it again: dotyard link $tool, to stop using it: dotyard unlink $tool"
  elif ! tool_is_known "$tool"; then
    # Its name can be a typing mistake: check_unknown_tools_in_config asks about that.
    show_tool_detail "$tool: not installed, and dotyard doesn't know this tool; when the name is right, run: dotyard link $tool"
  elif ! package_manager_works "$TOOL_PACKAGE_MANAGER"; then
    report_failed_check "$tool: not installed, and its package $TOOL_PACKAGE needs $TOOL_PACKAGE_MANAGER, which can't be used here; install $TOOL_PACKAGE_MANAGER, or take $tool out of dotyard.conf with: dotyard unlink $tool"
  else
    set_install_problem "$TOOL_PACKAGE_MANAGER"
    if [[ -n $INSTALL_PROBLEM ]]; then
      report_failed_check "$tool: not installed, and $INSTALL_PROBLEM, then run: dotyard doctor fix $tool"
      return 0
    fi
    report_repairable_problem "$tool: not installed" \
      "$tool: install $TOOL_PACKAGE with $TOOL_PACKAGE_MANAGER" repair_tool_package "$tool"
  fi
}

# Installs the package of a tool. Its hook doesn't run: a hook can do anything, and the
# user has only said yes to the package.
#   $1: the tool
# Exit code: 1 when it failed.
repair_tool_package() {
  install_tool_package "$1" || return 1
  if tool_has_hook "$1"; then
    NEXT_STEPS+="$1: run its hook too, with: dotyard link $1"$'\n'
  fi
}

# ─── The links ──────────────────────────────────────────────────────────

# Why a file with secrets can't be filled in now, and what to do. Empty when it may work.
# Set by set_secrets_problem.
SECRETS_PROBLEM=""

# Sets SECRETS_PROBLEM.
#   $1: the full path of the file with the references
set_secrets_problem() {
  local manager program_name
  SECRETS_PROBLEM=""
  if file_waits_for_password_manager "$1"; then
    SECRETS_PROBLEM="no password manager is chosen; set password_manager under [[settings]] in dotyard.conf to one of: $PASSWORD_MANAGERS"
    return 0
  fi
  # A manager is always one word.
  for manager in $(list_managers_for_file "$1"); do
    program_name="$("print_program_for_$manager")"
    if ! command -v "$program_name" >/dev/null 2>&1; then
      SECRETS_PROBLEM="it needs $program_name, the program of $manager, which isn't installed; install it"
    fi
  done
}

# Checks one link of a tool, whatever kind of link it is.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
check_link() {
  local tool="$1" source="$2" destination="$3" destination_path link_text state_text repair_text
  local link_problem=""
  FOLDER_LINK_PROBLEM=""
  destination_path="$(full_destination_path "$destination")"
  set_link_state "$source" "$destination"
  state_text="$(describe_link_state "$LINK_STATE" "$destination_path")"
  link_text="$tool: config/$source -> $(shown_destination_path "$destination")"
  repair_text="$tool: link $(shown_destination_path "$destination") to config/$source"
  if [[ $LINK_IS_COPY == true ]]; then
    repair_text="$tool: copy config/$source to $destination, as root"
    set_root_problem
    link_problem="$ROOT_PROBLEM"
  elif [[ $LINK_HAS_SECRETS == true ]]; then
    repair_text="$tool: fill in $(shown_destination_path "$destination") from config/$source"
    set_secrets_problem "$DOTYARD_REPO/config/$source"
    link_problem="$SECRETS_PROBLEM"
  fi

  if [[ $LINK_STATE == injected ]]; then
    check_permissions_of "$destination_path" go-rwx
    if ! filled_file_has_source "$destination_path" "$(calculate_sha256 <"$DOTYARD_REPO/config/$source")"; then
      if tool_has_to_be_complete "$tool"; then
        report_link_to_repair "$link_text: older than its source in the repo" "$repair_text again" \
          "$link_problem" "$tool" "$source" "$destination"
      fi
      return 0
    fi
  fi
  # Only for a link that isn't right, because this takes time.
  if [[ $destination != /* ]] && ! link_state_is_good "$LINK_STATE" && tool_has_to_be_complete "$tool"; then
    set_folder_link_problem "$tool" "$destination_path"
  fi
  if link_state_is_good "$LINK_STATE"; then
    if tool_has_to_be_complete "$tool"; then
      set_unfilled_secrets_problem "$tool" "$source" "$destination"
      if [[ -n $UNFILLED_SECRETS_PROBLEM ]]; then
        report_failed_check "$UNFILLED_SECRETS_PROBLEM"
        return 0
      fi
    fi
    show_tool_detail "$link_text ($state_text)"
  elif ! tool_has_to_be_complete "$tool"; then
    show_tool_detail "$link_text: $state_text (not in dotyard.conf)"
  elif [[ $LINK_STATE == hidden ]]; then
    # Doctor doesn't use sudo, so it can't say whether this is a problem.
    log warn "$link_text: $state_text"
  elif [[ -n $FOLDER_LINK_PROBLEM ]]; then
    report_failed_check "$FOLDER_LINK_PROBLEM"
  elif folder_of_link_is_broken "$destination_path"; then
    report_failed_check "$link_text: can't be made, because $(shorten_home_path "$(nearest_existing_path "$destination_path")") is a link to nothing; remove that link, then run: dotyard doctor fix $tool"
  elif link_has_one_right_answer "$source" "$destination_path"; then
    report_link_to_repair "$link_text: $state_text" "$repair_text" "$link_problem" "$tool" "$source" "$destination"
  else
    # Something of the user's own is there. link asks about it, and makes a backup.
    report_failed_check "$link_text: $state_text; to choose what happens with it, run: dotyard link $tool"
  fi
}

# Reports a link that repair_link can repair, or the step the user has to take first.
#   $1: what is wrong
#   $2: what the repair does
#   $3: why it can't work now, and what to do. Empty when it may work.
#   $4 to $6: the tool, the source and the destination
report_link_to_repair() {
  if [[ -n $3 ]]; then
    report_failed_check "$1, and $3, then run: dotyard doctor fix $4"
  else
    report_repairable_problem "$1" "$2" repair_link "$4" "$5" "$6"
  fi
}

# Says whether a link that isn't right can be repaired without a choice of the user:
# there is nothing in its place, or only a link of dotyard's own to where the repo was
# before. Uses LINK_STATE.
#   $1: the source, a path in config/
#   $2: the full path of the link
link_has_one_right_answer() {
  case "$LINK_STATE" in
    # symlink: an old link to a config that has secrets now.
    missing | symlink) return 0 ;;
    # A link to nothing. dotyard's own always end in config/ and the source.
    broken) [[ $(readlink "$2") == */config/"$1" ]] ;;
    *) return 1 ;;
  esac
}

# Says whether a folder above a path is a link to nothing, so that nothing can be made
# in it.
#   $1: the full path
folder_of_link_is_broken() {
  local existing_path
  existing_path="$(nearest_existing_path "$1")"
  [[ $existing_path != "$1" && -L $existing_path && ! -e $existing_path ]]
}

# Puts one config in its place, as dotyard link does.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
# Exit code: 1 when it isn't in place afterwards.
repair_link() {
  create_link "$1" "$2" "$3"
}

# ─── The hook ───────────────────────────────────────────────────────────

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

# Checks the hook of a tool, when it has one.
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
    show_tool_detail "$tool: hook $shown_path is not for ${PLATFORM:-this platform}"
  else
    show_tool_detail "$tool: hook $shown_path"
  fi
}
