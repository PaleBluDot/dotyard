# The interactive setup: dotyard without a command.
#
# This prepares the run. The setup screen in ui/setup-screen.sh does the rest.

# Runs the interactive setup.
# Exit code: 1 when something went wrong.
cmd_interactive() {
  local tool
  local -a tools_used_here=()
  require_manifest
  while IFS= read -r tool; do
    if tool_is_used_here "$tool"; then
      tools_used_here+=("$tool")
    fi
  done < <(list_manifest_tools)
  ask_sudo_password link ${tools_used_here[@]+"${tools_used_here[@]}"}
  require_terminal
  # Only one line per tool. The details go to the log.
  QUIET=true
  show_setup_screen
  print_next_steps
  if [[ $SETUP_FAILED == true ]]; then
    exit 1
  fi
}
