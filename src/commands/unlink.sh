# The unlink command: removes tools and their links.

# unlink [tool...]: remove each tool's package, unlink its configs, take
# it off config.yml. No tool = pick from config.yml (never all of them at
# once without asking).
cmd_unlink() {
  if [[ $# -eq 0 ]]; then
    _interactive_unlink
    return 0
  fi
  _require_config
  _pick_tools unlink "$@"
  _require_sudo unlink ${TOOLS[@]+"${TOOLS[@]}"}
  local tool good="" bad=""
  for tool in ${TOOLS[@]+"${TOOLS[@]}"}; do
    CHANGED=false
    if ! _unlink_tool "$tool"; then
      bad="${bad:+$bad, }$tool"
    elif [[ $CHANGED == true ]]; then
      good="${good:+$good, }$tool"
    fi
  done
  _summary unlinked "$good" "$bad"
  if [[ -n $bad ]]; then
    exit 1
  fi
}
