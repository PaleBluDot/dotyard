# The link command: installs tools and links their configs.
#
# This handles the list of tools. set-up-tool.sh does the work for each one.

# link [tool...]: install each tool's package if it's missing, link its
# configs, run its hook, add it to config.yml (--required: to required:).
# No tool = every tool in config.yml.
cmd_link() {
  require_manifest
  if [[ $REQUIRED_FLAG == true && $# -eq 0 ]]; then
    log error "link --required needs the tools to add, e.g. dotyard link --required git"
    exit 2
  fi
  # settings.shell (set by hand, or a config.yml from another machine):
  # required here, so a full link installs it; chsh after the tools.
  local shell
  shell="$(print_setting shell)"
  if [[ $# -eq 0 && -n $shell ]] && tool_is_used_here "$shell" && ! tool_is_required "$shell"; then
    move_tool_to_config_list "$shell" required
  fi
  choose_tools link "$@"
  ask_sudo_password link ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}
  local tool good="" bad="" as=tools
  if [[ $REQUIRED_FLAG == true ]]; then
    as=required
  fi
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    SOMETHING_CHANGED=false
    if ! tool_is_used_here "$tool"; then
      if [[ $# -gt 0 ]]; then
        log warn "$tool: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool")); skipped"
      else
        log debug "$tool: not used on ${PLATFORM:-this platform}; skipped"
      fi
      continue
    fi
    hold_success_messages
    if ! set_up_tool "$tool" "$as"; then
      show_held_messages
      bad="${bad:+$bad, }$tool"
    else
      finish_held_messages "$tool"
      if [[ $SOMETHING_CHANGED == true ]]; then
        good="${good:+$good, }$(print_tool_with_version "$tool")"
      fi
    fi
  done
  render_theme_if_changed
  if [[ $# -eq 0 ]]; then
    change_login_shell || true
  fi
  print_run_summary linked "$good" "$bad"
  print_next_steps
  if [[ -n $bad ]]; then
    exit 1
  fi
}
