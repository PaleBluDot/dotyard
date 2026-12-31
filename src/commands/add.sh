# The add command: moves a config from ~/.config into the dotfiles repo.
#
# It copies the config into the repo and puts a link to the repo where the config
# was. It writes in dotyard.conf only when the manifests and the defaults don't fit
# the tool.
#
# One rule keeps this safe: add never deletes anything of the user. The config is kept
# as a backup. A copy that the repo has already is only replaced with --force, and then
# it is kept too, next to the config: ~/.config/bat.repo.bak for bat. It is outside the
# repo, so that git can't commit a secret in it that it ignored before.

# How the last add_one_tool went: added, failed or skipped.
ADD_RESULT=""

# The place of the new copy until it is complete, and where the older copy from the repo
# goes. Set by add_one_tool. The first one is next to the copy of the tool. Its name
# starts with a dot, so dotyard never takes it for a tool.
UNFINISHED_COPY=""
OLDER_COPY_BACKUP=""

# For undo_copy_into_repo. The tool that is being copied, as long as the link to its copy
# isn't there; empty when there is nothing to undo. And the permissions that its older
# copy in the repo had; empty when there was no older copy.
TOOL_TO_UNDO=""
OLDER_COPY_PERMISSIONS=""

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
    # Not "if add_one_tool": Bash then ignores failed commands inside it.
    add_one_tool "$tool"
    case "$ADD_RESULT" in
      added) added_tools="${added_tools:+$added_tools, }$tool" ;;
      failed) failed_tools="${failed_tools:+$failed_tools, }$tool" ;;
    esac
  done
  run_last_hooks "$failed_tools"
  if [[ -n $FAILED_LAST_HOOKS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_LAST_HOOKS"
  fi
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
  UNFINISHED_COPY="$DOTYARD_REPO/config/.$tool.dotyard-new"
  OLDER_COPY_BACKUP="$config_path.repo$BACKUP_SUFFIX"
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
  # -ef: both are the same file or folder on the disk, whether the config itself is
  # a link or a folder above it.
  if [[ $config_path -ef $repo_path ]]; then
    log warn "$tool: $(shorten_home_path "$config_path") is already linked to the repo"
    if tool_is_in_config "$tool"; then
      ADD_RESULT=skipped
      return 0
    fi
    # As after an add that was stopped when the link was just made.
    finish_added_tool "$tool"
    return 0
  fi

  check_folder_is_without_dotfiles_repo "$tool" "$config_path" || return 0
  check_config_has_no_links_into_repo "$tool" "$config_path" || return 0
  check_config_has_no_real_secrets "$tool" "$config_path" || return 0
  check_place_is_free "$tool" "$config_path$BACKUP_SUFFIX" "an old backup" || return 0
  check_place_is_free "$tool" "$UNFINISHED_COPY" "a copy that another add didn't finish," || return 0
  check_repo_copy_can_be_replaced "$tool" "$repo_path" || return 0

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy $(shorten_home_path "$config_path") -> config/$tool"
    log info "dry run, would replace $(shorten_home_path "$config_path") with symlink -> config/$tool, and keep it as $(shorten_home_path "$config_path$BACKUP_SUFFIX")"
    finish_added_tool "$tool"
    return 0
  fi
  if ! copy_config_into_repo "$tool" "$config_path" "$repo_path" ||
    ! move_aside "$tool" "$config_path" "$config_path$BACKUP_SUFFIX" ||
    ! create_symlink "$tool" "$repo_path" ".config/$tool"; then
    undo_unfinished_replacement
    # When the config couldn't go back, a message has said where it is.
    if [[ -e $config_path || -L $config_path ]]; then
      log error "$tool: not added; your config $(shorten_home_path "$config_path") is untouched"
    fi
    return 0
  fi
  TOOL_TO_UNDO=""
  forget_what_was_moved
  log warn "$tool: backed up $(shorten_home_path "$config_path") to $(shorten_home_path "$config_path$BACKUP_SUFFIX")"
  finish_added_tool "$tool"
}

# Checks that a config is really in ~/.config, and not partly in the repo already.
# dotyard link can have linked single files in it. A copy of such a link in the repo
# would lead to itself, or to a file that --force has just moved away.
#   $1: the tool
#   $2: the config
# Exit code: 1 when it has a link into the repo or is a broken link, after saying so.
check_config_has_no_links_into_repo() {
  local tool="$1" config_path="$2" link_path link_target
  if [[ ! -e $config_path ]]; then
    log error "$tool: $(shorten_home_path "$config_path") is a broken link, so there is nothing to add; run dotyard unlink $tool first, or remove the link yourself if dotyard didn't make it"
    return 1
  fi
  # The first find below is for the config itself, which can be a link. The / in the
  # second one makes it look in the folder that such a link leads to. That fails for a
  # single file, which has nothing in it.
  # -print0 and -d '': a name can have a line break in it.
  while IFS= read -r -d '' link_path; do
    link_target="$(readlink "$link_path")"
    # A relative link starts from the folder the link is in.
    if [[ $link_target != /* ]]; then
      link_target="$(dirname "$link_path")/$link_target"
    fi
    if is_inside_dotfiles_repo "$link_target"; then
      log error "$tool: $(shorten_home_path "$link_path") is a link into your dotfiles repo, so this can't be added; run dotyard unlink $tool first"
      return 1
    fi
  done < <(
    find "$config_path" -prune -type l -print0
    find "$config_path/" -type l -print0 2>/dev/null
  )
}

# Says whether a file is the same file on the disk as one of the others, also through a
# link.
#   $1: the full path of the file
#   $2 and further: the full paths of the others. They don't have to exist.
is_same_file_as_one_of() {
  local file_path="$1" other_path
  shift
  for other_path in "$@"; do
    if [[ $file_path -ef $other_path ]]; then
      return 0
    fi
  done
  return 1
}

# Checks that a config has no file with real secrets from a password manager. A copy in
# the repo would publish them with the next git push. Also with --force.
#
# The content alone can't tell: a program can have replaced the file with only the value.
# So every file in a place where dotyard fills one in counts, and so does its backup.
#   $1: the tool
#   $2: the config, a file, a folder, or a link to one
# Exit code: 1 when it has one, after naming them all.
check_config_has_no_real_secrets() {
  local tool="$1" config_path="$2" file_path place has_secrets=false
  local -a places_with_secrets=()
  while IFS= read -r place; do
    places_with_secrets+=("$place" "$place$BACKUP_SUFFIX")
  done < <(list_places_with_secrets)
  # Two times find, as in check_config_has_no_links_into_repo. A link to another folder
  # isn't followed: cp doesn't do that either.
  while IFS= read -r -d '' file_path; do
    # .dotyard-inject: what stays behind when dotyard is killed while it fills in a file.
    if [[ ${file_path##*/} == .dotyard-inject.* ]] || file_has_header_of_secret_file "$file_path" ||
      { [[ -f $file_path ]] &&
        is_same_file_as_one_of "$file_path" ${places_with_secrets[@]+"${places_with_secrets[@]}"}; }; then
      log error "$tool: $(shorten_home_path "$file_path") can have real secrets in it, from your password manager"
      has_secrets=true
    fi
  done < <(
    find "$config_path" -prune -print0
    find "$config_path/" \( -type f -o -type l \) -print0 2>/dev/null
  )
  if [[ $has_secrets == true ]]; then
    log error "$tool: not added, also not with --force: the secrets would end up in your dotfiles repo. Delete all files named above, or move them out of ~/.config, then run add again. Giving them another name isn't enough"
    return 1
  fi
}

# Checks that nothing is in a place that add needs. It can be the only copy of
# something, so add never deletes or replaces it.
#   $1: the tool
#   $2: the full path of the place
#   $3: what is probably there, for the message
# Exit code: 1 when something is there, after saying so.
check_place_is_free() {
  if [[ -e $2 || -L $2 ]]; then
    log error "$1: $3 $(shorten_home_path "$2") is in the way; check it, move it away, then run add again"
    return 1
  fi
}

# Checks that a copy in the repo may be replaced: only with --force, and when there is
# room to keep it. Without a copy in the repo it is fine.
#   $1: the tool
#   $2: the copy in the repo
# Exit code: 1 when it may not, after saying why.
check_repo_copy_can_be_replaced() {
  local tool="$1" repo_path="$2"
  if [[ ! -e $repo_path && ! -L $repo_path ]]; then
    return 0
  fi
  if [[ $FORCE != true ]]; then
    log error "$tool: config/$tool already exists in the repo; use --force to replace it"
    return 1
  fi
  check_place_is_free "$tool" "$OLDER_COPY_BACKUP" "an older copy from your repo," || return 1
  log warn "$tool: --force: replacing config/$tool in the repo, and keeping the older one as $(shorten_home_path "$OLDER_COPY_BACKUP")"
}

# Copies a config into the dotfiles repo. The copy is made next to its place and moved
# in when it is complete. An older copy is first moved to OLDER_COPY_BACKUP.
#   $1: the tool
#   $2: the config, a file or a folder
#   $3: the full path to copy it to
# Exit code: 1 when a step failed. undo_copy_into_repo undoes the steps before it.
copy_config_into_repo() {
  local tool="$1" config_path="$2" repo_path="$3" path_to_copy="$2"
  OLDER_COPY_PERMISSIONS=""
  if [[ -e $repo_path || -L $repo_path ]]; then
    OLDER_COPY_PERMISSIONS="$(print_file_permissions "$repo_path")" || return 1
  fi
  # From here on, a failure and Ctrl-C have something to undo.
  TOOL_TO_UNDO="$tool"
  undo_replacement_when_stopped
  run_cmd mkdir -p "$DOTYARD_REPO/config" || return 1
  # When the config is a link to somewhere else, copy what it points to.
  if [[ -L $config_path ]]; then
    path_to_copy="$(resolve_symlinks "$config_path")"
  fi
  if [[ -d $config_path ]]; then
    run_cmd cp -R "$path_to_copy" "$UNFINISHED_COPY" || return 1
  else
    run_cmd cp "$path_to_copy" "$UNFINISHED_COPY" || return 1
  fi
  # git can't keep the files of a repo that is inside another one.
  if [[ -e $UNFINISHED_COPY/.git ]]; then
    run_cmd rm -rf "$UNFINISHED_COPY/.git" || return 1
    log warn "$tool: left .git out of the copy in the repo; it stays in $(shorten_home_path "$config_path$BACKUP_SUFFIX")"
  fi
  if [[ -e $repo_path || -L $repo_path ]]; then
    # It can hold secrets that git ignores, so only the user may read it, already before
    # it moves. chmod on a link would change what the link leads to.
    if [[ ! -L $repo_path ]]; then
      run_cmd chmod go-rwx "$repo_path" || return 1
    fi
    run_cmd mv "$repo_path" "$OLDER_COPY_BACKUP" || return 1
    log warn "$tool: moved the older config/$tool out of the repo to $(shorten_home_path "$OLDER_COPY_BACKUP")"
  fi
  run_cmd mv "$UNFINISHED_COPY" "$repo_path" || return 1
  log success "$tool: copied $(shorten_home_path "$config_path") -> config/$tool"
}

# Undoes copy_config_into_repo, because the link couldn't be made or a signal stopped
# dotyard. The config itself is still in ~/.config, in its place or as a backup. Does
# nothing when nothing was copied. When rm fails, it says itself what is left.
#
# Only undo_unfinished_replacement calls this, with signals ignored. A signal can come
# between any two steps, so this looks at what is on the disk and not at which step was
# the last. It doesn't use run_cmd, which would stop the run again after Ctrl-C.
undo_copy_into_repo() {
  local tool="$TOOL_TO_UNDO" repo_path="$DOTYARD_REPO/config/$TOOL_TO_UNDO"
  TOOL_TO_UNDO=""
  # -ef: when the link is there after all, it needs the new copy.
  if [[ -z $tool || $HOME/.config/$tool -ef $repo_path ]]; then
    return 0
  fi

  if [[ -e $UNFINISHED_COPY || -L $UNFINISHED_COPY ]]; then
    # The new copy didn't get to its place, so what is there is the older one.
    rm -rf "$UNFINISHED_COPY" || true
  elif [[ -z $OLDER_COPY_PERMISSIONS || -e $OLDER_COPY_BACKUP || -L $OLDER_COPY_BACKUP ]]; then
    # There was no older copy or it was moved away, so this is the new one.
    rm -rf "$repo_path" || true
  fi

  if [[ -e $OLDER_COPY_BACKUP || -L $OLDER_COPY_BACKUP ]]; then
    # Both are there when mv was stopped halfway, which can happen when ~/.config is on
    # another disk than the repo. Only the user can say which one is complete.
    if [[ -e $repo_path || -L $repo_path ]] || ! mv "$OLDER_COPY_BACKUP" "$repo_path"; then
      log error "$tool: couldn't put the older config/$tool back in the repo. It is at $(shorten_home_path "$OLDER_COPY_BACKUP"), and a part of it can be in config/$tool; check both"
      return 0
    fi
    log info "$tool: put the older config/$tool back in the repo"
  fi
  if [[ -n $OLDER_COPY_PERMISSIONS && ! -L $repo_path ]]; then
    chmod "$OLDER_COPY_PERMISSIONS" "$repo_path"
  fi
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

# Shows the lines that a new tool needs in dotyard.conf, because writing them failed.
# Without them, dotyard doesn't know that the tool is used here.
#   $1: the tool
show_lines_to_add_by_hand() {
  local tool="$1" lines_to_add=""
  if [[ -n $PACKAGE_TO_WRITE ]]; then
    lines_to_add+="[[$tool.package]]"$'\n'"$PACKAGE_MANAGER_TO_WRITE = $PACKAGE_TO_WRITE"$'\n'
  fi
  if ! tool_links_whole_folder "$tool"; then
    lines_to_add+="[[$tool.link]]"$'\n'"folder = ~/.config/$tool"$'\n'
  fi
  if ! tool_is_in_config "$tool"; then
    lines_to_add+="[[tools]]"$'\n'"$tool"$'\n'
  fi
  log error "$tool: your config is linked, but dotyard.conf couldn't be changed. Make sure that these lines are in $(shorten_home_path "$DOTYARD_CONFIG"), then run dotyard link $tool:"
  show_file_names "${lines_to_add%$'\n'}"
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

# Finishes a tool that add has linked: writes its sections in dotyard.conf, makes its
# other links, runs its hook and puts it in the list of tools. Sets ADD_RESULT. It
# doesn't install anything: a tool with a config is there already, and a failed install
# would leave it out of dotyard.conf. A dry run only says what would be written.
#   $1: the tool
finish_added_tool() {
  local tool="$1"
  if ! write_sections_for_new_tool "$tool"; then
    show_lines_to_add_by_hand "$tool"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    ADD_RESULT=added
    return 0
  fi
  # Read everything again, now that the tool is in the repo.
  reload_manifest
  FILES_ARE_SEARCHED=false
  SOMETHING_CHANGED=false
  if ! link_tool_configs "$tool" || ! run_tool_hook "$tool"; then
    return 0
  fi
  # A tool that is already required stays required.
  if tool_is_in_config "$tool" || move_tool_to_config_list "$tool" tools; then
    ADD_RESULT=added
  else
    show_lines_to_add_by_hand "$tool"
  fi
}
