# The unlink command: removes tools and their links.
#
# Without a tool name it shows a list to pick from. It never removes every tool
# without asking.

# Runs dotyard unlink.
#   $@: the tools, or nothing to pick from a list
# Exit code: 1 when a tool failed, 2 for an unknown tool.
cmd_unlink() {
  local tool changed_tools="" failed_tools=""
  if [[ $# -eq 0 ]]; then
    unlink_picked_tools
    return 0
  fi
  require_manifest
  choose_tools unlink "$@"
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
