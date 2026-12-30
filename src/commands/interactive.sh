# The interactive setup: dotyard without a command.
#
# This prepares the run. The setup screen in ui/setup-screen.sh does the rest.

# Runs the interactive setup.
# Exit code: 1 when something went wrong.
cmd_interactive() {
  require_manifest
  require_terminal
  # Only one line per tool. The details go to the log.
  QUIET=true
  show_setup_screen
  print_next_steps
  if [[ $SETUP_FAILED == true ]]; then
    exit 1
  fi
}
