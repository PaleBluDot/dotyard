# The link command: installs tools and links their configs.
#
# This goes through the tools. set_up_tool in link/set-up-tool.sh does the work
# for each one.

# Runs dotyard link.
#   $@: the tools, or nothing for every tool in dotyard.conf
# Exit code: 1 when a tool, an extra package, a font or a repo failed, 2 for wrong arguments.
cmd_link() {
  local tool position=0 changed_tools="" failed_tools="" config_list=tools
  require_manifest
  if [[ $REQUIRED_FLAG == true ]]; then
    config_list=required
    if [[ $# -eq 0 ]]; then
      log error "link --required needs the tools to add, e.g. dotyard link --required git"
      exit 2
    fi
  fi
  if [[ $# -eq 0 ]]; then
    require_shell_from_config
  fi
  choose_tools link "$@"
  ask_sudo_password link ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}

  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    position=$((position + 1))
    if ! tool_is_used_here "$tool"; then
      explain_skipped_tool "$tool" "$#"
      continue
    fi
    WORK_IN_PROGRESS="$tool"
    # This tool and the ones after it.
    install_packages_of_next_tools "${SELECTED_TOOLS[@]:position-1}"
    SOMETHING_CHANGED=false
    # Nothing to do gives one line per tool instead of one for every link.
    hold_success_messages
    if ! set_up_tool "$tool" "$config_list"; then
      show_held_messages
      failed_tools="${failed_tools:+$failed_tools, }$tool"
      continue
    fi
    finish_held_messages "$tool"
    if [[ $SOMETHING_CHANGED == true ]]; then
      changed_tools="${changed_tools:+$changed_tools, }$(print_tool_with_version "$tool")"
      FINISHED_WORK="$changed_tools"
    fi
  done
  WORK_IN_PROGRESS=""

  if [[ $# -eq 0 ]]; then
    install_extra_packages
    if [[ -n $FAILED_EXTRA_PACKAGES ]]; then
      failed_tools="${failed_tools:+$failed_tools, }$FAILED_EXTRA_PACKAGES"
    fi
    # When this fails, it has added a next step for the user.
    change_login_shell "$(print_setting shell)" || true
    install_fonts
    clone_own_repos
  fi
  # Only the tools and packages: a font or a repo can have the same name as a tool.
  run_last_hooks "$failed_tools"
  # These two are empty when a tool was named.
  if [[ -n $FAILED_FONTS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_FONTS"
  fi
  if [[ -n $FAILED_OWN_REPOS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_OWN_REPOS"
  fi
  if [[ -n $CHANGED_LAST_HOOKS ]]; then
    changed_tools="${changed_tools:+$changed_tools, }$CHANGED_LAST_HOOKS"
  fi
  if [[ -n $FAILED_LAST_HOOKS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_LAST_HOOKS"
  fi
  print_run_summary linked "$changed_tools" "$failed_tools"
  print_next_steps
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}

# Makes the shell setting in dotyard.conf a required tool, so that it is
# installed. It isn't yet when the user wrote that setting by hand, or copied
# dotyard.conf from another machine.
require_shell_from_config() {
  local shell_name
  shell_name="$(print_setting shell)"
  if [[ -n $shell_name ]] && tool_is_used_here "$shell_name" && ! tool_is_required "$shell_name"; then
    move_tool_to_config_list "$shell_name" required
  fi
}

# Says that a tool isn't used on this platform. That is a warning when the user
# named the tool.
#   $1: the tool
#   $2: how many tools the user named
explain_skipped_tool() {
  if [[ $2 -gt 0 ]]; then
    log warn "$1: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$1")); skipped"
  else
    log debug "$1: not used on ${PLATFORM:-this platform}; skipped"
  fi
}
