# The setup command: the setup screen, which "dotyard" alone starts too.
#
# This prepares the run. The setup screen in ui/setup-screen.sh does the rest.

# Says how to get a dotfiles repo, for when dotyard knows none that it can use.
explain_first_steps() {
  if [[ -n $DOTYARD_REPO ]]; then
    print_always "$(print_missing_repo_message)"
    print_always ""
  fi
  print_always "dotyard sets up the tools in your dotfiles repo. Where is it?"
  print_always ""
  print_always_lines "$(print_ways_to_get_repo)"
  print_always ""
  print_always "After that, dotyard setup lets you choose your tools."
}

# Runs dotyard setup. On a machine without a dotfiles repo it only explains what
# to do first.
# Exit code: 1 when something went wrong, 2 when it gets an argument.
#
# shellcheck disable=SC2120  # main passes the arguments, through "cmd_$name"
cmd_setup() {
  if [[ $# -gt 0 ]]; then
    log error "setup takes no arguments (got: $*)"
    exit 2
  fi
  if ! dotfiles_repo_is_there; then
    explain_first_steps
    return 0
  fi
  require_manifest
  require_terminal "the setup screen" link
  show_setup_screen
  make_waiting_first_commit
  print_next_steps
  if [[ $SETUP_FAILED == true ]]; then
    exit 1
  fi
}
