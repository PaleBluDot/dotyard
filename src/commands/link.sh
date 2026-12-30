# The link command: installs tools and links their configs.
#
# This handles the list of tools. set-up-tool.sh does the work for each one.

# link [tool...]: install each tool's package if it's missing, link its
# configs, run its hook, add it to config.yml (--required: to required:).
# No tool = every tool in config.yml.
cmd_link() {
  _require_config
  if [[ $REQUIRED_FLAG == true && $# -eq 0 ]]; then
    log error "link --required needs the tools to add, e.g. dotyard link --required git"
    exit 2
  fi
  # settings.shell (set by hand, or a config.yml from another machine):
  # required here, so a full link installs it; chsh after the tools.
  local shell
  shell="$(_cfg_setting shell)"
  if [[ $# -eq 0 && -n $shell ]] && _tool_is_used_here "$shell" && ! _tool_is_required "$shell"; then
    _config_set "$shell" required
  fi
  _pick_tools link "$@"
  _require_sudo link ${TOOLS[@]+"${TOOLS[@]}"}
  local tool good="" bad="" as=tools
  if [[ $REQUIRED_FLAG == true ]]; then
    as=required
  fi
  for tool in ${TOOLS[@]+"${TOOLS[@]}"}; do
    CHANGED=false
    if ! _tool_is_used_here "$tool"; then
      if [[ $# -gt 0 ]]; then
        log warn "$tool: not used on ${PLATFORM:-this platform} ($(_not_used_reason "$tool")); skipped"
      else
        log debug "$tool: not used on ${PLATFORM:-this platform}; skipped"
      fi
      continue
    fi
    _tool_hold
    if ! _link_tool "$tool" "$as"; then
      _tool_release
      bad="${bad:+$bad, }$tool"
    else
      _tool_done "$tool"
      if [[ $CHANGED == true ]]; then
        good="${good:+$good, }$(_tool_with_version "$tool")"
      fi
    fi
  done
  _render_theme
  if [[ $# -eq 0 ]]; then
    _shell_apply || true
  fi
  _summary linked "$good" "$bad"
  _next_steps
  if [[ -n $bad ]]; then
    exit 1
  fi
}
