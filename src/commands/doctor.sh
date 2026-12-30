# The doctor command: checks what dotyard needs, and repairs what it can.
#
# Every check shows one line. The checks are in the other doctor- files, and in
# setup/.

# How many checks have failed in this run.
FAILED_CHECKS=0

# Shows a check that passed.
#   $1: the message
report_passed_check() {
  log unchanged "$1"
}

# Shows a check that failed, and counts it.
#   $1: the message
report_failed_check() {
  log error "$1"
  FAILED_CHECKS=$((FAILED_CHECKS + 1))
}

# Shows the result of all checks. Stops the run with exit code 1 when one of
# them failed.
#   $1: what was run: doctor, or doctor and a tool
finish_checks() {
  if [[ $FAILED_CHECKS -gt 0 ]]; then
    log error "$1: $FAILED_CHECKS check(s) failed"
    exit 1
  fi
  log unchanged "$1: all checks passed"
}

# Checks only what one tool needs.
#   $1: the tool. An unknown one stops the run with exit code 2.
run_checks_for_one_tool() {
  local tool="$1"
  report_config_mistakes
  check_operating_system
  check_yq
  check_manifest
  if [[ $MANIFEST_IS_VALID == true ]]; then
    if ! tool_exists "$tool"; then
      log error "unknown tool: $tool (tools: $(join_manifest_tool_names))"
      exit 2
    fi
    load_settings
    match_config_to_installed_tools
    # Only a tool with clones needs git.
    if [[ -n $(list_tool_clones "$tool") ]]; then
      check_git
    fi
    check_one_tool_in_detail "$tool"
  fi
  finish_checks "doctor $tool"
}

# Runs dotyard doctor.
#   $1: a tool, or nothing to check everything
# Exit code: 1 when a check failed, 2 for wrong arguments.
cmd_doctor() {
  if [[ $# -gt 1 ]]; then
    log error "doctor takes at most one tool (got: $*)"
    exit 2
  fi
  if [[ $# -eq 1 ]]; then
    run_checks_for_one_tool "$1"
    return 0
  fi
  report_config_mistakes
  report_wrong_tool_names_in_config
  # The order matters: the later checks need git, yq and the tools.
  check_operating_system
  check_git
  check_yq
  check_manifest
  # Before load_settings and the line after it, which can change dotyard.conf.
  warn_about_unknown_tools_in_config
  load_settings
  match_config_to_installed_tools
  check_machine_config
  warn_about_old_theme_setting
  check_dotyard_command
  check_ssh_agent
  check_all_tools
  warn_about_links_to_missing_theme
  note_hand_installed_packages
  note_ignored_files_without_backup
  finish_checks doctor
}
