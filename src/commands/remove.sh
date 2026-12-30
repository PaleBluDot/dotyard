# The remove command: takes a tool out of the dotfiles repo, undoing add.
#
# The package stays installed. The link has to be the one that add made, so that
# another config is never removed by accident.

# How the last remove_one_tool went: removed or failed.
REMOVE_RESULT=""

# Runs dotyard remove.
#   $@: the tools
# Exit code: 1 when a tool failed, 2 without a tool name.
cmd_remove() {
  local tool removed_tools="" failed_tools=""
  require_manifest
  if [[ $# -eq 0 ]]; then
    log error "remove needs a tool name, e.g. dotyard remove foot"
    exit 2
  fi
  SELECTED_TOOLS=("$@")
  for tool in "$@"; do
    tool="$(basename "$tool")"
    # Not "if remove_one_tool": Bash then ignores failed commands inside it.
    remove_one_tool "$tool"
    if [[ $REMOVE_RESULT == removed ]]; then
      removed_tools="${removed_tools:+$removed_tools, }$tool"
    else
      failed_tools="${failed_tools:+$failed_tools, }$tool"
    fi
  done
  print_run_summary removed "$removed_tools" "$failed_tools"
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}

# Says whether the config in ~/.config is a link to the config in the repo.
#   $1: the tool
config_is_linked_to_repo() {
  local config_path="$HOME/.config/$1"
  [[ -L $config_path && $(resolve_symlinks "$config_path") == "$(resolve_symlinks "$DOTYARD_REPO/config/$1")" ]]
}

# Takes one tool out of the repo, and sets REMOVE_RESULT.
#   $1: the tool
remove_one_tool() {
  local tool="$1"
  REMOVE_RESULT=failed
  check_tool_can_be_removed "$tool" || return 0
  if [[ $DRY_RUN == true ]]; then
    show_what_remove_would_do "$tool"
    REMOVE_RESULT=removed
    return 0
  fi

  if config_is_linked_to_repo "$tool"; then
    restore_config_from_backup "$tool" || return 0
  elif [[ -e $HOME/.config/$tool || -L $HOME/.config/$tool ]]; then
    log warn "$tool: --force left the live config alone because it is not the repo link"
  fi
  remove_tool_sections "$tool" || return 0
  move_tool_to_config_list "$tool" none || return 0
  run_cmd rm -rf "$DOTYARD_REPO/config/$tool"
  log success "$tool: removed config/$tool from the repo"
  REMOVE_RESULT=removed
}

# Checks that a tool can be removed without losing something. With --force only
# checks that it is a tool.
#   $1: the tool
# Exit code: 1 when it can't, after saying why.
check_tool_can_be_removed() {
  local tool="$1" config_path="$HOME/.config/$1" shown_config backup_path
  if ! tool_name_is_valid "$tool"; then
    log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
    return 1
  fi
  if folder_is_not_a_tool "$tool"; then
    log error "$tool: config/$tool isn't a tool; leaving it alone"
    return 1
  fi
  if [[ $FORCE == true ]]; then
    return 0
  fi
  check_tool_is_not_required "$tool" remove || return 1
  shown_config="$(shorten_home_path "$config_path")"
  backup_path="$config_path$BACKUP_SUFFIX"
  if [[ ! -e $DOTYARD_REPO/config/$tool ]]; then
    log error "$tool: config/$tool doesn't exist in the repo"
    return 1
  fi
  if [[ ! -L $config_path ]]; then
    log error "$tool: $shown_config is not a repo symlink; leaving it alone"
    return 1
  fi
  if ! config_is_linked_to_repo "$tool"; then
    log error "$tool: $shown_config points outside the repo; leaving it alone"
    return 1
  fi
  if [[ ! -e $backup_path && ! -L $backup_path ]]; then
    log error "$tool: no backup at $(shorten_home_path "$backup_path"); use --force to remove it without restoring the old config"
    return 1
  fi
}

# For a dry run: says what would happen.
#   $1: the tool
show_what_remove_would_do() {
  local tool="$1" config_path="$HOME/.config/$1" shown_config backup_path
  shown_config="$(shorten_home_path "$config_path")"
  backup_path="$config_path$BACKUP_SUFFIX"
  if config_is_linked_to_repo "$tool"; then
    log info "dry run, would unlink $shown_config"
    if [[ -e $backup_path || -L $backup_path ]]; then
      log info "dry run, would restore $(shorten_home_path "$backup_path") to $shown_config"
    else
      log warn "$tool: dry run, no backup exists; --force would leave the config path absent"
    fi
  elif [[ -L $config_path ]]; then
    log warn "$tool: dry run, would leave the unrelated symlink $shown_config alone"
  elif [[ -e $config_path ]]; then
    log warn "$tool: dry run, would leave the real config $shown_config alone"
  fi
  remove_tool_sections "$tool"
  log info "dry run, would remove $tool from config.yml"
  log info "dry run, would remove config/$tool from the repo"
}

# Removes the link and puts the backup in its place.
#   $1: the tool
# Exit code: 1 when the backup couldn't be put back.
restore_config_from_backup() {
  local tool="$1" config_path="$HOME/.config/$1" shown_config shown_backup backup_path
  backup_path="$config_path$BACKUP_SUFFIX"
  shown_config="$(shorten_home_path "$config_path")"
  shown_backup="$(shorten_home_path "$backup_path")"
  run_cmd rm -f "$config_path" || return 1
  if [[ ! -e $backup_path && ! -L $backup_path ]]; then
    log warn "$tool: removed the repo link; no backup was available to restore"
    return 0
  fi
  if ! run_cmd mv "$backup_path" "$config_path"; then
    log error "$tool: couldn't restore $shown_backup; the repo link was removed"
    return 1
  fi
  log success "$tool: restored $shown_config from $shown_backup"
}
