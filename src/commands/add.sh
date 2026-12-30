# The add command: moves a config from ~/.config into the dotfiles repo.
#
# It copies the config into the repo, adds the tool to manifest.yml, and puts a
# link to the repo where the config was.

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

# Says whether a text can be the name of a tool. The name becomes a part of
# paths and of yq expressions, so other characters aren't safe.
#   $1: the text
tool_name_is_valid() {
  [[ $1 =~ ^[A-Za-z0-9._-]+$ ]]
}

# Says whether manifest.yml has an entry for a tool.
#   $1: the tool
manifest_has_entry() {
  local entry
  entry="$(query_yaml ".tools.\"$1\" // \"\"" 2>/dev/null || true)"
  [[ -n $entry && $entry != "null" && $entry != '""' ]]
}

# Moves the config of one tool into the repo, and sets ADD_RESULT.
#   $1: the tool
add_one_tool() {
  local tool="$1" config_path="$HOME/.config/$1" repo_path="$DOTYARD_REPO/config/$1" package
  ADD_RESULT=failed
  if ! tool_name_is_valid "$tool"; then
    log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
    return 0
  fi
  if [[ ! -e $config_path && ! -L $config_path ]]; then
    log error "$tool: $(shorten_home_path "$config_path") does not exist"
    return 0
  fi
  if [[ -L $config_path && $(resolve_symlinks "$config_path") == "$(resolve_symlinks "$repo_path")" ]]; then
    log warn "$tool: $(shorten_home_path "$config_path") is already linked to the repo"
    ADD_RESULT=skipped
    return 0
  fi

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
  if manifest_has_entry "$tool"; then
    if [[ $FORCE != true ]]; then
      log error "$tool: already exists in manifest.yml; use --force to overwrite"
      return 0
    fi
    log warn "$tool: --force: updating entry in manifest.yml"
  fi

  package="$(find_package_of_tool "$tool")"
  if [[ -n $package ]]; then
    log info "$tool: detected package on ${PLATFORM:-this platform}: $package"
  else
    log debug "$tool: no package detected on ${PLATFORM:-this platform}"
  fi

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy $(shorten_home_path "$config_path") -> config/$tool"
    log info "dry run, would add $tool to manifest.yml (package.${PLATFORM:-all}: ${package:-<none>}, links: $tool: \$HOME/.config/$tool)"
    log info "dry run, would replace $(shorten_home_path "$config_path") with symlink -> config/$tool"
    ADD_RESULT=added
    return 0
  fi
  copy_config_into_repo "$tool" "$config_path" "$repo_path"
  add_tool_to_manifest "$tool" "$package"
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

# Writes the entry of a tool in manifest.yml. An older entry is replaced as a
# whole, so that nothing of it stays behind.
#   $1: the tool
#   $2: its package on this platform, or nothing
add_tool_to_manifest() {
  local tool="$1" package="$2" package_field=""
  if [[ -n $package && -n ${PLATFORM:-} ]]; then
    package_field="\"package\": {\"$PLATFORM\": \"$package\"}, "
  fi
  yq eval -i ".tools.\"$tool\" = {$package_field\"links\": {\"$tool\": \"\$HOME/.config/$tool\"}}" "$DOTYARD_TOOLS"
  # Keep the tools in the order of the alphabet.
  yq eval -i '.tools |= sort_keys(.)' "$DOTYARD_TOOLS"
  log success "$tool: added to manifest.yml"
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

# Links the new tool, and sets ADD_RESULT.
#   $1: the tool
link_added_tool() {
  # Read manifest.yml again, now that the tool is in it.
  MANIFEST_LOADED=false
  MANIFEST_TOOL_NAMES=""
  load_manifest
  SOMETHING_CHANGED=false
  if set_up_tool "$1" tools; then
    ADD_RESULT=added
  fi
}
