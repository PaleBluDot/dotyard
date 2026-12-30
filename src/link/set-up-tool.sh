# Sets up or removes one tool from start to finish.
#
# _link_tool installs the package, links the configs, clones the repos, runs the
# hook and updates config.yml. _unlink_tool undoes that. The link and unlink
# commands and the setup screen all use these two.

# Install, link, clone and run the hook for one tool, then put it in
# config.yml: $2 = tools (link), required (link --required), or keep
# (update: config.yml stays as it is). Returns 1 on failure, and then
# config.yml isn't changed. Links even when there was nothing to install
# (plan Section 18).
_link_tool() {
  local tool="$1" as="${2:-keep}"
  if ! _install_package "$tool"; then
    return 1
  fi
  if ! _link_configs "$tool"; then
    return 1
  fi
  if ! _run_hook "$tool"; then
    return 1
  fi
  case "$as" in
    required) _config_set "$tool" required ;;
    tools)
      # Already in config.yml (also as required): left as it is.
      if ! _tool_is_listed "$tool"; then
        _config_set "$tool" tools
      fi
      ;;
  esac
}

# "tool (version)": the installed version; for a tool not installed yet
# in a dry run, the version that would be installed.
_tool_with_version() {
  local tool="$1"
  if [[ $(_tool_installed "$tool") == true ]]; then
    _with_version "$tool" "$(_tool_installed_version "$tool")"
  elif [[ $DRY_RUN == true && -n $(tool_package "$tool") ]]; then
    _with_version "$tool" "$(package_available_version "$(tool_package "$tool")")"
  else
    echo "$tool"
  fi
}

# Remove the package, unlink, take the tool off config.yml. A required
# tool needs --force (then it comes off required:). Returns 1 on failure;
# a failed removal leaves the links and config.yml as they were. Hook
# steps aren't undone.
_unlink_tool() {
  local tool="$1"
  if _tool_is_required "$tool" && [[ $FORCE != true ]]; then
    log error "$tool: required on this machine (config.yml); kept it. dotyard unlink --force $tool removes it"
    return 1
  fi
  if ! _remove_package "$tool"; then
    return 1
  fi
  # Clones before links: an old folder link may be how a clone is reached.
  if ! _unclone_tool "$tool"; then
    return 1
  fi
  if ! _unlink_configs "$tool"; then
    return 1
  fi
  _unlink_old_folder_link "$tool"
  if [[ $KEEP_CONFIG != true ]]; then
    _config_set "$tool" none
  fi
}
