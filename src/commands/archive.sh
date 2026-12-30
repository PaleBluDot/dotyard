# The archive command: puts away tools that the user no longer uses.
#
# It removes the links, takes the tool off dotyard.conf, and moves its config
# from config/ to archive/ in the dotfiles repo. Nothing is deleted, the package
# and the clones stay, and nothing is committed.

# Runs dotyard archive.
#   $@: the tools
# Exit code: 1 when a tool can't be archived or the user says no, 2 without a
# tool name or for an unknown tool.
cmd_archive() {
  local tool archived_tools="" failed_tools=""
  require_manifest
  # choose_tools would take every tool when none is named.
  if [[ $# -eq 0 ]]; then
    log error "archive needs a tool name, e.g. dotyard archive foot"
    exit 2
  fi
  stop_at_archived_tool "$@"
  choose_tools archive "$@"
  # Everything is checked before the first change.
  for tool in "${SELECTED_TOOLS[@]}"; do
    check_tool_can_be_archived "$tool" || exit 1
  done
  ask_to_archive "${SELECTED_TOOLS[@]}" || exit 1
  ask_sudo_password unlink "${SELECTED_TOOLS[@]}"

  for tool in "${SELECTED_TOOLS[@]}"; do
    if archive_one_tool "$tool"; then
      archived_tools="${archived_tools:+$archived_tools, }$tool"
    else
      failed_tools="${failed_tools:+$failed_tools, }$tool"
    fi
  done
  print_run_summary archived "$archived_tools" "$failed_tools"
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}

# Stops the run with exit code 1 when one of the tools is archived already.
# Without this the message would be that the tool is unknown.
#   $@: the tools
stop_at_archived_tool() {
  local tool
  for tool in "$@"; do
    if tool_is_archived "$tool"; then
      log error "$tool: already archived. $(explain_how_to_bring_back "$tool")"
      exit 1
    fi
  done
}

# Checks that a tool can be archived without replacing something in archive/.
#   $1: the tool
# Exit code: 1 when it can't, after saying why.
check_tool_can_be_archived() {
  local tool="$1" config_path="$DOTYARD_REPO/config/$1" archived_path="$DOTYARD_REPO/archive/$1"
  check_tool_is_not_required "$tool" archive || return 1
  if [[ ! -e $config_path && ! -L $config_path ]]; then
    log error "$tool: there is no config/$tool in your dotfiles repo to archive"
    return 1
  fi
  # Also with --force: that one can be the only copy of an older config.
  if [[ -e $archived_path || -L $archived_path ]]; then
    log error "$tool: archive/$tool already exists in your dotfiles repo; rename that one first"
    return 1
  fi
}

# Asks once whether to archive the tools. --force and a dry run don't ask.
#   $@: the tools
# Exit code: 1 when the user says no.
ask_to_archive() {
  local question="Remove the links of these tools and move their configs to archive/: $*?"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: $question"
    return 0
  fi
  if [[ $FORCE != true ]] && ! ask_yes_or_no "$question"; then
    log warn "archived nothing"
    return 1
  fi
}

# Archives one tool. Stops at the first step that fails. The config is moved
# last, so until then "dotyard link" can put everything back.
#   $1: the tool
# Exit code: 1 when a step failed.
archive_one_tool() {
  local tool="$1"
  # The same as unlink does, without removing the package and the clones.
  unlink_tool_configs "$tool" || return 1
  remove_old_folder_links "$tool"
  move_tool_to_config_list "$tool" none || return 1
  move_config_to_archive "$tool" || return 1
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: moved config/$tool to archive/$tool in your dotfiles repo"
    print_result "$(explain_how_to_bring_back "$tool")"
  fi
}

# Moves the config of a tool from config/ to archive/.
#   $1: the tool
# Exit code: 1 when it couldn't be moved, after saying so.
move_config_to_archive() {
  local tool="$1"
  if ! run_cmd mkdir -p "$DOTYARD_REPO/archive" ||
    ! run_cmd mv "$DOTYARD_REPO/config/$tool" "$DOTYARD_REPO/archive/$tool"; then
    log error "$tool: couldn't move config/$tool to archive/; dotyard link $tool sets it up again"
    return 1
  fi
}

# Prints how to use an archived tool again. That is one move, so there is no
# dotyard command for it.
#   $1: the tool
explain_how_to_bring_back() {
  # %q quotes a path with spaces, so that the line can be copied.
  printf 'To bring it back: mv %q %q (then: dotyard link %s)\n' \
    "$DOTYARD_REPO/archive/$1" "$DOTYARD_REPO/config/$1" "$1"
}
