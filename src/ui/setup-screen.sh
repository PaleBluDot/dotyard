# The setup screen, where you choose the tools for this machine.
#
# show_setup_screen goes through the steps. The user first answers all
# questions, and only after a yes something is changed. Leaving before that leaves
# the machine and dotyard.conf as they were:
#   1. which tools        ui/pick-setup-tools.sh
#   2. which are required ui/pick-setup-tools.sh
#   3. the login shell    ui/pick-login-shell.sh
#   4. the fonts          ui/setup-fonts.sh, only with a desktop
#   5. password manager   ui/setup-password-manager.sh, only when a picked tool
#                         has secrets and dotyard.conf doesn't name one yet
#   6. name and email     ui/setup-git-identity.sh, only when git doesn't know them
# Then the question whether to go on is in ui/setup-plan.sh, and the work on the tools and
# the login shell in ui/apply-setup.sh. The user's own repos have no question:
# ui/setup-own-repos.sh.
#
# A new step is one file, with functions for its question, its lines in the summary and its
# work. Call the question in ask_setup_questions and the work in show_setup_screen, both
# below, and the summary in show_setup_plan, in ui/setup-plan.sh.

# The tools on the screen, what is known about them, and what is chosen for them.
# These lists belong together: number 3 in each of them is about the same tool. The
# state of a tool is looked up once, because that is slow with many tools.
SETUP_TOOLS=()           # the names
SETUP_STATE_TEXTS=()     # what the list says, such as "installed, linked"
SETUP_IS_INSTALLED=()    # true = installed before this screen
SETUP_IS_LINKED=()       # true = every link was in place before this screen
SETUP_HAS_SECRETS=()     # true = one of its config files has a reference to a secret
SETUP_WAS_IN_CONFIG=()   # true = in dotyard.conf before this screen
SETUP_IS_SELECTED=()     # true = the user wants it on this machine
SETUP_IS_REQUIRED=()     # true = unlink and this screen keep it
SETUP_REMOVES_PACKAGE=() # true = switching it off removes its package too

# The login shell that was picked, or nothing when there is nothing to change.
PICKED_SHELL=""

# true once something on the setup screen went wrong.
SETUP_FAILED=false

# true when dotyard init started the setup screen. Leaving it then says how to go on.
SETUP_STARTED_BY_INIT=false

# Says that the user left the setup screen before anything was changed.
print_setup_cancelled() {
  if [[ $GUM_WAS_INSTALLED == true ]]; then
    print_always "Cancelled; only gum was installed."
  else
    print_always "Cancelled; nothing changed."
  fi
  if [[ $SETUP_STARTED_BY_INIT == true ]]; then
    print_always "Your dotfiles repo stays in $(shorten_home_path "$DOTYARD_REPO"). To go on later: dotyard setup"
  fi
}

# Fills the lists: every tool used on this platform, with its state and what
# dotyard.conf says about it.
load_setup_tools() {
  local tool installed in_config required
  SETUP_TOOLS=()
  SETUP_STATE_TEXTS=()
  SETUP_IS_INSTALLED=()
  SETUP_IS_LINKED=()
  SETUP_HAS_SECRETS=()
  SETUP_REMOVES_PACKAGE=()
  SETUP_WAS_IN_CONFIG=()
  SETUP_IS_SELECTED=()
  SETUP_IS_REQUIRED=()
  while IFS= read -r tool; do
    if ! tool_is_used_here "$tool"; then
      continue
    fi
    installed=false
    # read_settings_without_writing has made this list.
    if is_line_in_list "$tool" "$INSTALLED_TOOL_NAMES"; then
      installed=true
    fi
    set_tool_state "$tool" "$installed"
    in_config=false
    if tool_is_in_config "$tool"; then
      in_config=true
    fi
    required=false
    if tool_is_required "$tool"; then
      required=true
    fi
    SETUP_TOOLS+=("$tool")
    SETUP_STATE_TEXTS+=("$TOOL_STATE_TEXT")
    SETUP_IS_INSTALLED+=("$TOOL_IS_INSTALLED")
    SETUP_IS_LINKED+=("$TOOL_IS_LINKED")
    # set_tool_state looked at the links, and this comes with it.
    SETUP_HAS_SECRETS+=("$TOOL_HAS_SECRETS")
    SETUP_REMOVES_PACKAGE+=(false)
    SETUP_WAS_IN_CONFIG+=("$in_config")
    SETUP_IS_SELECTED+=("$in_config")
    SETUP_IS_REQUIRED+=("$required")
  done < <(list_manifest_tools)
}

# Asks everything: the steps, and whether to go on. While it runs,
# SETUP_ASKS_QUESTIONS is true, so that log_run_end can tell what Ctrl-C stopped.
# Exit code: 1 when there is nothing to do or the user left, after saying so.
ask_setup_questions() {
  SETUP_ASKS_QUESTIONS=true
  # A step fails when the user cancels it.
  if ! pick_setup_tools || ! pick_required_tools || ! pick_login_shell || ! pick_fonts ||
    ! pick_password_manager || ! pick_git_identity; then
    SETUP_ASKS_QUESTIONS=false
    print_setup_cancelled
    return 1
  fi
  if ! show_setup_plan; then
    SETUP_ASKS_QUESTIONS=false
    return 1
  fi
  if ! confirm_setup_plan; then
    SETUP_ASKS_QUESTIONS=false
    print_setup_cancelled
    return 1
  fi
  # This stops the run when sudo is refused, so it comes before any change.
  ask_sudo_password_for_setup
  SETUP_ASKS_QUESTIONS=false
}

# Shows the setup screen and does what was chosen. SETUP_FAILED is true after it
# when something went wrong.
show_setup_screen() {
  SETUP_FAILED=false
  load_setup_tools
  if [[ ${#SETUP_TOOLS[@]} -eq 0 ]]; then
    print_always ""
    print_always "Tools: none for ${PLATFORM:-this platform} (add one with: dotyard add <tool>)"
    return 0
  fi
  print_on_terminal ""
  if ! ask_setup_questions; then
    return 0
  fi
  write_settings_after_yes
  save_picked_fonts
  save_picked_password_manager
  print_always ""
  YES_COVERS_ALL_QUESTIONS=true
  apply_picked_tools
  YES_COVERS_ALL_QUESTIONS=false
  apply_picked_shell
  apply_picked_fonts
  apply_git_identity
  apply_own_repos
  explain_password_steps
  run_last_hooks_after_setup
  # After the hooks: one of them can turn on the ssh-agent. It says itself what is wrong, and
  # that is no reason to call the setup failed.
  if picked_git_can_sign; then
    set_up_git_signing || true
  fi
  print_setup_result
}

# Asks for the sudo password when a package or a system file needs it. Once, and
# before the work, so that nobody has to wait for the question. Stops the run with
# exit code 1 when sudo isn't there or is refused.
ask_sudo_password_for_setup() {
  local reason="packages or system files to change"
  if [[ $DRY_RUN == true || $EUID -eq 0 || -z $PLAN_NEEDS_ROOT ]]; then
    return 0
  fi
  if [[ -n $PLAN_PACKAGE_TO_UNPACK_FONTS ]]; then
    reason+=" ($PLAN_PACKAGE_TO_UNPACK_FONTS, to unpack fonts)"
  fi
  if command -v sudo >/dev/null 2>&1 && ask_sudo_password_because "$PLAN_NEEDS_ROOT: $reason"; then
    return 0
  fi
  log error "$PLAN_NEEDS_ROOT: this needs root, and sudo isn't installed or was refused; nothing changed"
  print_always "To set up the rest, run dotyard setup again and switch these off: $PLAN_NEEDS_ROOT"
  exit 1
}
