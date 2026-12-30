# The add command: moves a config from ~/.config into the dotfiles repo.
#
# It copies the config into the repo and puts a link to the repo where the config
# was. It writes in dotyard.conf only when the manifests and the defaults don't fit
# the tool.
#
# One rule keeps this safe: add never deletes the only copy of anything, also not
# with --force. The config is always kept as a backup. --force only replaces a copy
# in the repo that git has completely, and that one is deleted last, when the link is
# there.

# How the last add_one_tool went: added, failed or skipped.
ADD_RESULT=""

# Two places in config/, next to the copy of the tool. A tool's name can't start with
# a dot, so dotyard never takes one of these for a tool. Set by add_one_tool.
# UNFINISHED_COPY is the new copy until it is complete. REPLACED_COPY is the older
# copy that --force replaces, until the link is there.
UNFINISHED_COPY=""
REPLACED_COPY=""

# The full path of the new copy in the repo, as long as the link to it isn't there.
# Empty when there is nothing to undo. undo_copy_into_repo takes this copy out again.
COPY_WITHOUT_LINK=""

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
  UNFINISHED_COPY="$DOTYARD_REPO/config/.$tool.dotyard-new"
  REPLACED_COPY="$DOTYARD_REPO/config/.$tool.dotyard-old"
  check_no_replaced_copy_is_left "$tool" || return 0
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
  check_backup_can_be_made "$tool" "$config_path" || return 0
  check_repo_copy_can_be_replaced "$tool" "$repo_path" || return 0

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy $(shorten_home_path "$config_path") -> config/$tool"
    log info "dry run, would replace $(shorten_home_path "$config_path") with symlink -> config/$tool, and keep it as $(shorten_home_path "$config_path$BACKUP_SUFFIX")"
    finish_added_tool "$tool"
    return 0
  fi
  if ! copy_config_into_repo "$tool" "$config_path" "$repo_path" ||
    ! replace_config_with_link "$tool" "$config_path" "$repo_path"; then
    undo_copy_into_repo
    # When the config couldn't go back, a message has said where it is.
    if [[ -e $config_path || -L $config_path ]]; then
      log error "$tool: not added; your config $(shorten_home_path "$config_path") is untouched"
    fi
    return 0
  fi
  delete_replaced_copy "$tool"
  finish_added_tool "$tool"
}

# Checks that no add was stopped while it replaced the copy in the repo. The older
# copy is then still aside, and this add would need that place.
#   $1: the tool
# Exit code: 1 when it is there, after naming it.
check_no_replaced_copy_is_left() {
  local tool="$1"
  if [[ -e $REPLACED_COPY || -L $REPLACED_COPY ]]; then
    log error "$tool: an add that was stopped left the older config/$tool of your dotfiles repo at $(shorten_home_path "$REPLACED_COPY"). Delete it if config/$tool is as you want it, or put it back in that place, then run add again"
    return 1
  fi
}

# Checks that a config is really in ~/.config, and not partly in the repo already.
# dotyard link can have linked single files in it. A copy of such a link in the repo
# would lead to itself, or to a file that --force has just replaced.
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

# Checks that no older backup is in the way of the one that add will make. That
# older one can be the only copy of something.
#   $1: the tool
#   $2: the config
# Exit code: 1 when there is an older backup, after saying so.
check_backup_can_be_made() {
  local tool="$1" config_path="$2" backup_path="$2$BACKUP_SUFFIX"
  if [[ -e $backup_path || -L $backup_path ]]; then
    log error "$tool: an old backup $(shorten_home_path "$backup_path") is in the way of a backup of $(shorten_home_path "$config_path"); check it, move it away, then run add again"
    return 1
  fi
}

# Checks that a copy in the repo may be replaced: with --force, and when git has
# everything that is in it. Without a copy in the repo it is fine.
#   $1: the tool
#   $2: the copy in the repo
# Exit code: 1 when it may not, after saying why.
check_repo_copy_can_be_replaced() {
  local tool="$1" repo_path="$2" files_git_lacks
  if [[ ! -e $repo_path && ! -L $repo_path ]]; then
    return 0
  fi
  if [[ $FORCE != true ]]; then
    log error "$tool: config/$tool already exists in the repo; use --force to replace it"
    return 1
  fi
  if ! files_git_lacks="$(list_what_git_lacks "$tool")"; then
    log error "$tool: git can't say whether it has everything in config/$tool, so nothing changed"
    return 1
  fi
  if [[ -n $files_git_lacks ]]; then
    log error "$tool: git doesn't have everything in config/$tool, so --force would lose it. Commit these or move them away, then run add again:"
    show_file_names "$files_git_lacks"
    return 1
  fi
  log warn "$tool: --force: replacing config/$tool in the repo"
}

# Prints what would be lost with the copy of a tool in the repo, one per line. git
# puts quotes around a name with special characters.
#   $1: the tool
# Exit code: not 0 when git failed, also when the dotfiles repo isn't a git repo.
list_what_git_lacks() {
  local tool="$1"
  # Changes that aren't committed, and untracked and ignored files. The line starts
  # with two letters for the kind. Without optional locks git writes nothing, as a dry
  # run needs.
  git -C "$DOTYARD_REPO" --no-optional-locks status --porcelain --untracked-files=normal --ignored -- "config/$tool" |
    sed -e 's/^!! \(.*\)$/\1 (ignored by git)/' -e t -e 's/^...//' || return 1
  # status is silent about files that git was told to skip. S is skip-worktree, and a
  # small letter is assume-unchanged.
  git -C "$DOTYARD_REPO" ls-files -v -- "config/$tool" |
    sed -n 's/^[S[:lower:]] \(.*\)$/\1 (git skips changes in it)/p' || return 1
  # Mode 160000 is a git repo inside this one: git only has the number of its commit.
  git -C "$DOTYARD_REPO" ls-files --stage -- "config/$tool" |
    sed -n 's/^160000 [0-9a-f]* [0-3][[:space:]]\(.*\)$/\1 (a git repo of its own)/p' || return 1
}

# Copies a config into the dotfiles repo. The copy is made next to its place and moved
# in when it is complete, so a failure before that changes nothing. An older copy is
# moved to REPLACED_COPY.
#   $1: the tool
#   $2: the config, a file or a folder
#   $3: the full path to copy it to
# Exit code: 1 when a step failed. undo_copy_into_repo undoes the steps before it.
copy_config_into_repo() {
  local tool="$1" config_path="$2" repo_path="$3" path_to_copy="$2"
  run_cmd mkdir -p "$DOTYARD_REPO/config" || return 1
  # From an add that was stopped. It is only a copy: the config was still in its place.
  if [[ -e $UNFINISHED_COPY || -L $UNFINISHED_COPY ]]; then
    run_cmd rm -rf "$UNFINISHED_COPY" || return 1
  fi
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
    run_cmd mv "$repo_path" "$REPLACED_COPY" || return 1
  fi
  COPY_WITHOUT_LINK="$repo_path"
  run_cmd mv "$UNFINISHED_COPY" "$repo_path" || return 1
  log success "$tool: copied $(shorten_home_path "$config_path") -> config/$tool"
}

# Undoes copy_config_into_repo, because the link couldn't be made. The config itself
# is still in ~/.config, in its place or as a backup, so the new copy can go. Does
# nothing when nothing was copied. Not with run_cmd, so that this can also run after
# Ctrl-C. A dry run never gets here.
undo_copy_into_repo() {
  local repo_path="$COPY_WITHOUT_LINK"
  COPY_WITHOUT_LINK=""
  if [[ -n $UNFINISHED_COPY ]] && ! rm -rf "$UNFINISHED_COPY"; then
    log warn "couldn't delete an incomplete copy; delete it yourself: $(shorten_home_path "$UNFINISHED_COPY")"
  fi
  # -ef: when the link is there after all, it needs the new copy.
  if [[ -z $repo_path || $HOME/.config/${repo_path##*/} -ef $repo_path ]]; then
    return 0
  fi
  if ! rm -rf "$repo_path"; then
    log error "couldn't take the new copy out of the repo again; delete it yourself: $(shorten_home_path "$repo_path")"
  elif [[ -e $REPLACED_COPY || -L $REPLACED_COPY ]] && mv "$REPLACED_COPY" "$repo_path"; then
    log info "put the older config/${repo_path##*/} back in the repo"
  fi
  if [[ -e $REPLACED_COPY || -L $REPLACED_COPY ]]; then
    log error "couldn't put the older config/${repo_path##*/} back in the repo; it is at $(shorten_home_path "$REPLACED_COPY")"
  fi
}

# Deletes the older copy that --force replaced, now that the link to the new one is
# there. git has everything in it. Does nothing when nothing was replaced.
#   $1: the tool
delete_replaced_copy() {
  COPY_WITHOUT_LINK=""
  if [[ -e $REPLACED_COPY || -L $REPLACED_COPY ]] && ! run_cmd rm -rf "$REPLACED_COPY"; then
    log warn "$1: couldn't delete the older copy; delete it yourself: $(shorten_home_path "$REPLACED_COPY")"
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

# Puts a link to the copy in the repo where the config is. The config becomes a
# backup, also with --force.
#   $1: the tool
#   $2: the config
#   $3: the copy in the repo
# Exit code: 1 when there is no link. The config is then back in its place. When
# even that failed, a message says where it is.
replace_config_with_link() {
  local tool="$1" config_path="$2" repo_path="$3" backup_path="$2$BACKUP_SUFFIX"
  move_aside "$tool" "$config_path" "$backup_path" || return 1
  if ! create_symlink "$tool" "$repo_path" ".config/$tool"; then
    # create_symlink puts the config back when making the link fails, but not when
    # it stops before that. A second time does nothing.
    put_back_what_was_moved || true
    return 1
  fi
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
