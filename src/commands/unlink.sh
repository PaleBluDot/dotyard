# The unlink command: removes tools and their links.
#
# Without a tool name it shows a list to pick from. It never removes every tool
# without asking.

# Runs dotyard unlink.
#   $@: the tools, or nothing to pick from a list
# Exit code: 1 when a tool failed, 2 for an unknown tool.
cmd_unlink() {
  local tool changed_tools="" failed_tools=""
  local -a left_behind_tools=() other_tools=()
  if [[ $# -eq 0 ]]; then
    unlink_picked_tools
    return 0
  fi
  require_manifest
  for tool in "$@"; do
    if tool_is_left_behind "$tool"; then
      left_behind_tools+=("$tool")
    else
      other_tools+=("$tool")
    fi
  done
  # Without a name, choose_tools would take every tool.
  if [[ ${#other_tools[@]} -gt 0 ]]; then
    choose_tools unlink "${other_tools[@]}"
  fi
  # choose_tools doesn't know these: they aren't tools any more.
  SELECTED_TOOLS+=(${left_behind_tools[@]+"${left_behind_tools[@]}"})
  ask_sudo_password unlink ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    SOMETHING_CHANGED=false
    if ! take_down_tool "$tool"; then
      failed_tools="${failed_tools:+$failed_tools, }$tool"
    elif [[ $SOMETHING_CHANGED == true ]]; then
      changed_tools="${changed_tools:+$changed_tools, }$tool"
    fi
  done
  print_run_summary unlinked "$changed_tools" "$failed_tools"
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}
