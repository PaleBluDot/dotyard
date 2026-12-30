# The setup screen, where you choose the tools for this machine.
#
# show_setup_screen goes through the steps. The user first answers all
# questions, and only after a yes something is changed. Leaving before that leaves
# the machine and dotyard.conf as they were:
#   1. which tools        ui/pick-setup-tools.sh
#   2. which are required ui/pick-setup-tools.sh
#   3. the theme          ui/pick-theme-and-shell.sh
#   4. the login shell    ui/pick-theme-and-shell.sh
#   5. go on?             ui/setup-plan.sh
#   6. do it              ui/apply-setup.sh

# The tools on the screen, and what is chosen for them. These four lists belong
# together: number 3 in each of them is about the same tool.
SETUP_TOOLS=()        # the names
SETUP_WAS_IN_CONFIG=() # true = in dotyard.conf before this screen
SETUP_IS_SELECTED=()  # true = the user wants it on this machine
SETUP_IS_REQUIRED=()  # true = unlink and this screen keep it

# The theme that was picked, or nothing.
PICKED_THEME=""

# The login shell that was picked, or nothing.
PICKED_SHELL=""

# true once something on the setup screen went wrong.
SETUP_FAILED=false

# Fills the four lists: every tool used on this platform, with what dotyard.conf
# says about it.
load_setup_tools() {
  local tool in_config required
  SETUP_TOOLS=()
  SETUP_WAS_IN_CONFIG=()
  SETUP_IS_SELECTED=()
  SETUP_IS_REQUIRED=()
  while IFS= read -r tool; do
    if ! tool_is_used_here "$tool"; then
      continue
    fi
    in_config=false
    if tool_is_in_config "$tool"; then
      in_config=true
    fi
    required=false
    if tool_is_required "$tool"; then
      required=true
    fi
    SETUP_TOOLS+=("$tool")
    SETUP_WAS_IN_CONFIG+=("$in_config")
    SETUP_IS_SELECTED+=("$in_config")
    SETUP_IS_REQUIRED+=("$required")
  done < <(list_manifest_tools)
}

# Shows the setup screen and does what was chosen. SETUP_FAILED is true after it
# when something went wrong.
show_setup_screen() {
  SETUP_FAILED=false
  load_setup_tools
  print_always ""
  if [[ ${#SETUP_TOOLS[@]} -eq 0 ]]; then
    print_always "Tools: none for ${PLATFORM:-this platform} (add one with: dotyard add <tool>)"
    return 0
  fi
  # A step fails when the user cancels it.
  if ! pick_setup_tools || ! pick_required_tools || ! pick_theme || ! pick_login_shell; then
    print_always "Cancelled; nothing changed."
    return 0
  fi
  if ! show_setup_plan; then
    return 0
  fi
  if ! confirm_setup_plan; then
    print_always "Nothing changed."
    return 0
  fi
  # This stops the run when sudo is refused, so it comes before any change.
  ask_sudo_password_for_setup
  write_settings_after_yes
  print_always ""
  apply_picked_tools
  apply_picked_theme
  apply_picked_shell
  print_setup_result
}

# Asks for the sudo password when what was picked changes system files.
ask_sudo_password_for_setup() {
  local index
  local -a tools_to_set_up=() tools_to_remove=()
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      tools_to_set_up+=("${SETUP_TOOLS[index]}")
    elif [[ ${SETUP_WAS_IN_CONFIG[index]} == true ]]; then
      tools_to_remove+=("${SETUP_TOOLS[index]}")
    fi
  done
  ask_sudo_password link ${tools_to_set_up[@]+"${tools_to_set_up[@]}"}
  ask_sudo_password unlink ${tools_to_remove[@]+"${tools_to_remove[@]}"}
}
