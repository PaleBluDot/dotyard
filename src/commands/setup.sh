# The setup command: the setup screen, which "dotyard" alone starts too.
#
# This prepares the run. The setup screen in ui/setup-screen.sh does the rest.

# Says how to get a dotfiles repo, for a machine that has none yet.
explain_first_steps() {
  if [[ -n $DOTYARD_REPO ]]; then
    print_always "$(print_missing_repo_message)"
    print_always ""
  fi
  print_always "dotyard sets up the tools in your dotfiles repo, and this machine has none yet."
  print_always ""
  print_always "  You have one online:      dotyard init <git address or owner/repo>"
  print_always "  You have one in a folder: dotyard init --path <folder>"
  print_always "  You don't have one yet:   dotyard init"
  print_always ""
  print_always "After that, dotyard setup lets you choose your tools."
}

# Runs dotyard setup. On a machine without a dotfiles repo it only explains what
# to do first.
# Exit code: 1 when something went wrong, 2 when it gets an argument.
#
# shellcheck disable=SC2120  # main passes the arguments, through "cmd_$name"
cmd_setup() {
  local tool
  local -a tools_used_here=()
  if [[ $# -gt 0 ]]; then
    log error "setup takes no arguments (got: $*)"
    exit 2
  fi
  if ! dotfiles_repo_is_there; then
    explain_first_steps
    return 0
  fi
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
