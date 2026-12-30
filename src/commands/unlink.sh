# The unlink command: removes tools and their links.

# unlink [tool...]: remove each tool's package, unlink its configs, take
# it off config.yml. No tool = pick from config.yml (never all of them at
# once without asking).
cmd_unlink() {
  if [[ $# -eq 0 ]]; then
    unlink_picked_tools
    return 0
  fi
  require_manifest
  choose_tools unlink "$@"
  ask_sudo_password unlink ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}
  local tool good="" bad=""
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    SOMETHING_CHANGED=false
    if ! take_down_tool "$tool"; then
      bad="${bad:+$bad, }$tool"
    elif [[ $SOMETHING_CHANGED == true ]]; then
      good="${good:+$good, }$tool"
    fi
  done
  print_run_summary unlinked "$good" "$bad"
  if [[ -n $bad ]]; then
    exit 1
  fi
}
