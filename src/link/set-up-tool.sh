# Sets up or removes one tool from start to finish.
#
# The link and unlink commands and the setup screen all use these two functions.

# true = removing a tool leaves dotyard.conf as it is. Only wipe sets it.
KEEP_CONFIG=false

# Installs a tool's package, puts its configs in place, clones its repos, runs
# its hook, and adds it to dotyard.conf. Stops at the first step that fails, and
# dotyard.conf then stays as it was.
#   $1: the tool
#   $2: the list of dotyard.conf to put it in: tools or required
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

# Checks that a tool may be removed: a required tool may not. With --force the
# check always passes.
#   $1: the tool
#   $2: the command that removes it, for the message: unlink, remove or archive
# Exit code: 1 when it may not, after saying why.
check_tool_is_not_required() {
  if tool_is_required "$1" && [[ $FORCE != true ]]; then
    log error "$1: required on this machine (dotyard.conf); kept it. dotyard $2 --force $1 does it anyway"
    return 1
  fi
}

# Removes a tool's package, clones and links, and takes it off dotyard.conf. Stops
# at the first step that fails, and dotyard.conf then stays as it was. What its
# hook did is not undone.
#   $1: the tool
# Exit code: 1 when a step failed, or when the tool is required and --force
# isn't given.
take_down_tool() {
  local tool="$1"
  check_tool_is_not_required "$tool" unlink || return 1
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
