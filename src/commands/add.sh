# The add command: moves a config from ~/.config into the dotfiles repo.
#
# It copies the config into the repo and puts a link to the repo where the config
# was. It writes in dotyard.conf only when the manifests and the defaults don't
# fit the tool.

# How the last add_one_tool went: added, failed or skipped.
ADD_RESULT=""

# Runs dotyard add.
#   $@: the tools
# Exit code: 1 when a tool failed, 2 without a tool name.
cmd_add() {
  local tool added_tools="" failed_tools=""
  require_manifest
  if [[ $# -eq 0 ]]; then
    log error "add needs a tool name, e.g. dotyard add starship"
    exit 2
  fi
  SELECTED_TOOLS=("$@")
  for tool in "$@"; do
    # Also take a path, such as ~/.config/nvim/, and keep its last part.
    tool="${tool%/}"
    tool="${tool##*/}"
    # Not "if add_one_tool": Bash then ignores failed commands inside it, and a
    # config that wasn't copied could be removed.
    add_one_tool "$tool"
    case "$ADD_RESULT" in
      added) added_tools="${added_tools:+$added_tools, }$tool" ;;
      failed) failed_tools="${failed_tools:+$failed_tools, }$tool" ;;
    esac
  done
  render_theme_if_changed
  print_run_summary "added and linked" "$added_tools" "$failed_tools"
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}

# Moves the config of one tool into the repo, and sets ADD_RESULT.
#   $1: the tool
add_one_tool() {
  local tool="$1" config_path="$HOME/.config/$1" repo_path="$DOTYARD_REPO/config/$1" manager package
  ADD_RESULT=failed
  if ! tool_name_is_valid "$tool"; then
    log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
    return 0
  fi
  if [[ ! -e $config_path && ! -L $config_path ]]; then
    log error "$tool: $(shorten_home_path "$config_path") does not exist"
    return 0
  fi
  if folder_is_not_a_tool "$tool"; then
    log error "$tool: config/$tool in the repo is never a tool, so this can't be added"
    return 0
  fi
  # Before anything is changed: --force removes the copy in the repo below.
  package="$(find_package_of_tool "$tool")"
  manager="$(print_manager_of_package "$package")"
  if [[ -n $package && -z $manager ]]; then
    log warn "$tool: detected package $package, but it isn't in pacman's repos and no yay or paru here knows it, so dotyard can't install it on another machine"
  elif [[ $manager == yay || $manager == paru ]]; then
    log info "$tool: detected package on ${PLATFORM:-this platform}: $package, which comes from the AUR ($manager)"
  elif [[ -n $package ]]; then
    log info "$tool: detected package on ${PLATFORM:-this platform}: $package ($manager)"
  else
    log debug "$tool: no package detected on ${PLATFORM:-this platform}"
  fi
  prepare_new_tool "$tool" || return 0
  set_package_to_write "$tool" "$manager" "$package"
  check_new_tool_can_be_linked "$tool" || return 0
  if [[ -L $config_path && $(resolve_symlinks "$config_path") == "$(resolve_symlinks "$repo_path")" ]]; then
    log warn "$tool: $(shorten_home_path "$config_path") is already linked to the repo"
    ADD_RESULT=skipped
    return 0
  fi

  check_folder_is_without_dotfiles_repo "$tool" "$config_path" || return 0
  check_backup_can_be_made "$tool" "$config_path" || return 0

  if [[ -e $repo_path || -L $repo_path ]]; then
    if [[ $FORCE != true ]]; then
      log error "$tool: config/$tool already exists in the repo; use --force to overwrite"
      return 0
    fi
    log warn "$tool: --force: overwriting existing config/$tool in the repo"
    if [[ $DRY_RUN != true ]]; then
      run_cmd rm -rf "$repo_path"
    fi
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy $(shorten_home_path "$config_path") -> config/$tool"
    write_sections_for_new_tool "$tool"
    log info "dry run, would replace $(shorten_home_path "$config_path") with symlink -> config/$tool"
    ADD_RESULT=added
    return 0
  fi
  copy_config_into_repo "$tool" "$config_path" "$repo_path"
  if ! write_sections_for_new_tool "$tool"; then
    log error "$tool: stopped; $(shorten_home_path "$config_path") is still as it was, and config/$tool in the repo is a copy of it"
    return 0
  fi
  move_config_aside "$tool" "$config_path"
  link_added_tool "$tool"
}

# Checks that no older backup is in the way of the one that add will make. That
# older one can be the only copy of something. --force makes no backup.
#   $1: the tool
#   $2: the config
# Exit code: 1 when there is an older backup, after saying so.
check_backup_can_be_made() {
  local tool="$1" config_path="$2" backup_path="$2$BACKUP_SUFFIX"
  if [[ $FORCE == true ]]; then
    return 0
  fi
  if [[ -e $backup_path || -L $backup_path ]]; then
    log error "$tool: an old backup $(shorten_home_path "$backup_path") is in the way of a backup of $(shorten_home_path "$config_path"); check it, delete it, then run add again"
    return 1
  fi
}

# Copies a config into the dotfiles repo.
#   $1: the tool
#   $2: the config, a file or a folder
#   $3: the full path to copy it to
copy_config_into_repo() {
  local tool="$1" config_path="$2" repo_path="$3" path_to_copy="$2"
  run_cmd mkdir -p "$DOTYARD_REPO/config"
  # When the config is a link to somewhere else, copy what it points to.
  if [[ -L $config_path ]]; then
    path_to_copy="$(resolve_symlinks "$config_path")"
  fi
  if [[ -d $config_path ]]; then
    run_cmd cp -R "$path_to_copy" "$repo_path"
  else
    run_cmd cp "$path_to_copy" "$repo_path"
  fi
  # git can't keep the files of a repo that is inside another one.
  if [[ -d $repo_path/.git ]]; then
    run_cmd rm -rf "$repo_path/.git"
    log warn "$tool: removed .git from repo copy (nested repos not supported)"
  fi
  log success "$tool: copied $(shorten_home_path "$config_path") -> config/$tool"
}

# Writes the sections in dotyard.conf that a new tool needs. Most tools need none.
#   $1: the tool
# Exit code: 1 when the file couldn't be written.
write_sections_for_new_tool() {
  local tool="$1"
  if [[ -n $PACKAGE_TO_WRITE ]]; then
    write_tool_section "$tool" package "$PACKAGE_MANAGER_TO_WRITE" "$PACKAGE_TO_WRITE" || return 1
  fi
  if ! tool_links_whole_folder "$tool"; then
    write_tool_section "$tool" link folder "~/.config/$tool" || return 1
  fi
}

# Moves the config away, to make room for the link. It becomes a backup.
# check_backup_can_be_made has made sure that there is no older one. With
# --force there is no backup.
#   $1: the tool
#   $2: the config
move_config_aside() {
  local tool="$1" config_path="$2" backup_path="$2$BACKUP_SUFFIX"
  if [[ $FORCE == true ]]; then
    run_cmd rm -rf "$config_path"
    return 0
  fi
  run_cmd mv "$config_path" "$backup_path"
  log warn "$tool: backed up $(shorten_home_path "$config_path") to $(shorten_home_path "$backup_path")"
}

# Makes a tool known that isn't in the repo yet, so that its manifest and the
# defaults can be used.
#   $1: the tool
# Exit code: 1 when its manifest has mistakes in it, after showing them.
prepare_new_tool() {
  if ! tool_exists "$1" && ! load_shipped_manifest "$1"; then
    show_shipped_manifest_mistakes
    log error "$1: dotyard's own manifest has mistakes in it. Install dotyard again (see the README)"
    return 1
  fi
  add_tool_of_user "$1"
}

# Checks that a new tool gets its link on this machine. Otherwise its config would
# be moved away with nothing in its place.
#   $1: the tool
# Exit code: 1 when it wouldn't, after saying why.
check_new_tool_can_be_linked() {
  local tool="$1" shown_conf_file
  shown_conf_file="$(shorten_home_path "$DOTYARD_CONFIG")"
  if tool_field_equals "$tool" SOURCE_link user && ! tool_links_whole_folder "$tool"; then
    log error "$tool: your [[$tool.link]] in $shown_conf_file doesn't link the whole folder, and add does; remove that section first"
    return 1
  fi
  # The package that add will write makes the tool available here.
  if tool_misses_graphical_interface "$tool" || ! tool_is_for_this_platform "$tool" ||
    { [[ -z $PACKAGE_TO_WRITE ]] && ! tool_is_used_here "$tool"; }; then
    log error "$tool: not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool")); change that in $shown_conf_file first"
    return 1
  fi
}

# Links the new tool, runs its hook and puts it in dotyard.conf, and sets
# ADD_RESULT. It doesn't install anything: a tool with a config is there already,
# and a failed install would leave the config without its link.
#   $1: the tool
link_added_tool() {
  local tool="$1"
  # Read everything again, now that the tool is in the repo.
  reload_manifest
  SOMETHING_CHANGED=false
  if ! link_tool_configs "$tool" || ! run_tool_hook "$tool"; then
    return 0
  fi
  # A tool that is already required stays required.
  if tool_is_in_config "$tool" || move_tool_to_config_list "$tool" tools; then
    ADD_RESULT=added
  fi
}
