# Sets up or removes one tool from start to finish.
#
# The link and unlink commands and the setup screen all use these two functions.

# true = removing a tool leaves config.yml as it is. Only wipe sets it.
KEEP_CONFIG=false

# Installs a tool's package, puts its configs in place, clones its repos, runs
# its hook, and adds it to config.yml. Stops at the first step that fails, and
# config.yml then stays as it was.
#   $1: the tool
#   $2: the list of config.yml to put it in: tools or required
# Exit code: 1 when a step failed.
set_up_tool() {
  local tool="$1" config_list="$2"
  install_tool_package "$tool" || return 1
  link_tool_configs "$tool" || return 1
  run_tool_hook "$tool" || return 1
  # A tool that is already required stays required.
  if [[ $config_list == tools ]] && tool_is_in_config "$tool"; then
    return 0
  fi
  move_tool_to_config_list "$tool" "$config_list"
}

# Removes a tool's package, clones and links, and takes it off config.yml. Stops
# at the first step that fails, and config.yml then stays as it was. What its
# hook did is not undone.
#   $1: the tool
# Exit code: 1 when a step failed, or when the tool is required and --force
# isn't given.
take_down_tool() {
  local tool="$1"
  if tool_is_required "$tool" && [[ $FORCE != true ]]; then
    log error "$tool: required on this machine (config.yml); kept it. dotyard unlink --force $tool removes it"
    return 1
  fi
  remove_tool_package "$tool" || return 1
  # The clones go before the links: an old link to a whole folder can be the
  # way to a clone.
  remove_tool_clones "$tool" || return 1
  unlink_tool_configs "$tool" || return 1
  remove_old_folder_links "$tool"
  if [[ $KEEP_CONFIG != true ]]; then
    move_tool_to_config_list "$tool" none
  fi
}
