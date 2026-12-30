# Sets up or removes one tool from start to finish.
#
# set_up_tool installs the package, links the configs, clones the repos, runs the
# hook and updates config.yml. take_down_tool undoes that. The link and unlink
# commands and the setup screen all use these two.

# Install, link, clone and run the hook for one tool, then put it in
# config.yml: $2 = tools (link), required (link --required), or keep
# (update: config.yml stays as it is). Returns 1 on failure, and then
# config.yml isn't changed. Links even when there was nothing to install
# (plan Section 18).
set_up_tool() {
  local tool="$1" as="${2:-keep}"
  if ! install_tool_package "$tool"; then
    return 1
  fi
  if ! link_tool_configs "$tool"; then
    return 1
  fi
  if ! run_tool_hook "$tool"; then
    return 1
  fi
  case "$as" in
    required) move_tool_to_config_list "$tool" required ;;
    tools)
      # Already in config.yml (also as required): left as it is.
      if ! tool_is_in_config "$tool"; then
        move_tool_to_config_list "$tool" tools
      fi
      ;;
  esac
}

# "tool (version)": the installed version; for a tool not installed yet
# in a dry run, the version that would be installed.
print_tool_with_version() {
  local tool="$1"
  if [[ $(_tool_installed "$tool") == true ]]; then
    print_name_with_version "$tool" "$(print_installed_version "$tool")"
  elif [[ $DRY_RUN == true && -n $(print_tool_package "$tool") ]]; then
    print_name_with_version "$tool" "$(print_available_version "$(print_tool_package "$tool")")"
  else
    echo "$tool"
  fi
}

# Remove the package, unlink, take the tool off config.yml. A required
# tool needs --force (then it comes off required:). Returns 1 on failure;
# a failed removal leaves the links and config.yml as they were. Hook
# steps aren't undone.
take_down_tool() {
  local tool="$1"
  if tool_is_required "$tool" && [[ $FORCE != true ]]; then
    log error "$tool: required on this machine (config.yml); kept it. dotyard unlink --force $tool removes it"
    return 1
  fi
  if ! remove_tool_package "$tool"; then
    return 1
  fi
  # Clones before links: an old folder link may be how a clone is reached.
  if ! remove_tool_clones "$tool"; then
    return 1
  fi
  if ! unlink_tool_configs "$tool"; then
    return 1
  fi
  remove_old_folder_links "$tool"
  if [[ $KEEP_CONFIG != true ]]; then
    move_tool_to_config_list "$tool" none
  fi
}
