# The archive command: puts away tools that the user no longer uses.
#
# It removes the links, moves the tool's config from config/ to archive/ in the
# dotfiles repo, and takes the tool off dotyard.conf. Nothing is deleted, the
# package and the clones stay, and nothing is committed. On the user's other
# machines, dotyard update removes the links before it gets the change.

# Runs dotyard archive.
#   $@: the tools
# Exit code: 1 when a tool can't be archived or the user says no, 2 without a
# tool name, or for an unknown tool or a wrong name.
cmd_archive() {
  local tool archived_tools="" failed_tools=""
  require_manifest
  # choose_tools would take every tool when none is named.
  if [[ $# -eq 0 ]]; then
    log error "archive needs a tool name, e.g. dotyard archive foot"
    exit 2
  fi
  stop_at_wrong_tool_name "$@"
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

# Stops the run with exit code 2 when a name can't be the name of a tool. The
# names become paths, and .. would be the whole dotfiles repo.
#   $@: the tools
stop_at_wrong_tool_name() {
  local tool
  for tool in "$@"; do
    if ! tool_name_is_valid "$tool" || [[ $tool == . || $tool == .. ]]; then
      log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
      exit 2
    fi
  done
}

# Stops the run with exit code 1 when one of the tools is archived already.
# Without this the message would be that the tool is unknown.
#   $@: the tools
stop_at_archived_tool() {
  local tool
  for tool in "$@"; do
    if tool_is_archived "$tool"; then
      log error "$tool: already archived. To bring it back:"
      print_bring_back_command "$tool" >&2
      exit 1
    fi
  done
}

# Checks that a tool can be archived without losing or breaking something.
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
  check_no_other_tool_uses_config "$tool" || return 1
  check_theme_stays "$tool" || return 1
  check_system_files_can_be_removed "$tool" || return 1
  check_ignored_files_stay_ignored "$tool"
}

# Checks that no other tool links a file in this tool's config. Tools that are
# archived in the same run don't count.
#   $1: the tool
# Exit code: 1 when one does, after naming it.
check_no_other_tool_uses_config() {
  local tool="$1" other_tool source tools_to_archive
  tools_to_archive="$(printf '%s\n' "${SELECTED_TOOLS[@]}")"
  while IFS= read -r other_tool; do
    if is_line_in_list "$other_tool" "$tools_to_archive"; then
      continue
    fi
    while IFS=$'\t' read -r source _; do
      if [[ $source == "$tool" || $source == "$tool"/* ]]; then
        log error "$tool: $other_tool links config/$source, so config/$tool has to stay"
        return 1
      fi
    done < <(list_tool_links "$other_tool")
  done < <(list_manifest_tools)
}

# Checks that the theme of this machine doesn't go away with the tool. The themes
# are in config/omarchy.
#   $1: the tool
# Exit code: 1 when it would, after saying so.
check_theme_stays() {
  local theme
  if [[ $1 != omarchy ]]; then
    return 0
  fi
  theme="$(print_wanted_theme)"
  # A theme that comes with Omarchy itself isn't in the dotfiles repo.
  if [[ -n $theme && -d $(print_theme_folder "$theme") ]]; then
    log error "omarchy: the theme here is $theme, which is in config/omarchy/themes, so config/omarchy has to stay"
    return 1
  fi
}

# Checks that no system file of the tool was changed after dotyard copied it.
# Unlink leaves such a file alone, and once the tool is archived nothing knows
# that the file came from dotyard.
#   $1: the tool
# Exit code: 1 when there is one, after naming it.
check_system_files_can_be_removed() {
  local tool="$1" source destination
  # Without this the file can be the system's own: dotyard never copied it.
  if ! tool_is_in_config "$tool"; then
    return 0
  fi
  while IFS=$'\t' read -r source destination; do
    set_link_state "$source" "$destination"
    # Only a system file can have this state.
    if [[ $LINK_STATE == differs ]]; then
      log error "$tool: $destination differs from config/$source, so it would stay behind; run dotyard link $tool first, or remove the file"
      return 1
    fi
  done < <(list_tool_links "$tool")
}

# Checks that git also ignores the tool's ignored files once they are in
# archive/. Such a file can have a token in it, and "git add" would commit it.
#   $1: the tool
# Exit code: 1 when git would see one, after naming the files.
check_ignored_files_stay_ignored() {
  local tool="$1" visible_files
  if ! git -C "$DOTYARD_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    return 0
  fi
  if ! visible_files="$(list_files_ignored_only_in_config "$tool")"; then
    log error "$tool: couldn't ask git which files in config/$tool it ignores"
    return 1
  fi
  if [[ -n $visible_files ]]; then
    log error "$tool: git ignores these files now, but wouldn't in archive/$tool. Add them to .gitignore under archive/ too, or move them away:"
    # Not in the message above: that also goes to the system's journal.
    printf '%s\n' "$visible_files" >&2
    write_to_log_file "DEBUG" "  > $visible_files"
    return 1
  fi
}

# Prints the files of a tool that git ignores in config/ and wouldn't ignore in
# archive/, one per line, as paths in the repo.
#   $1: the tool
# Exit code: not 0 when git failed.
list_files_ignored_only_in_config() {
  local tool="$1" rule_file rule file_path
  # -z puts a zero byte after every name, so that any name can be read back.
  git -C "$DOTYARD_REPO" ls-files -z --others --ignored --exclude-standard -- "config/$tool" |
    print_ignore_rules |
    while IFS= read -r -d '' rule_file && IFS= read -r -d '' _ &&
      IFS= read -r -d '' rule && IFS= read -r -d '' file_path; do
      # A .gitignore in the tool's own folder moves along, so it keeps working.
      if [[ $rule_file != "config/$tool/"* ]]; then
        printf 'archive/%s\0' "${file_path#config/}"
      fi
    done |
    print_ignore_rules |
    while IFS= read -r -d '' rule_file && IFS= read -r -d '' _ &&
      IFS= read -r -d '' rule && IFS= read -r -d '' file_path; do
      # No rule, or one that starts with ! and so takes the file back in.
      if [[ -z $rule_file || $rule == '!'* ]]; then
        echo "config/${file_path#archive/}"
      fi
    done
}

# Reads paths in the repo from standard input, and prints for each one the last
# ignore rule that fits it: the file with the rule, the line in it, the rule and
# the path. A zero byte ends each of the four, and each path in the input. The
# first three are empty when no rule fits. The paths don't have to exist.
# Exit code: not 0 when git failed.
print_ignore_rules() {
  # Exit code 1 only means that git ignores none of them.
  git -C "$DOTYARD_REPO" check-ignore -z --verbose --non-matching --stdin || [[ $? -eq 1 ]]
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

# Archives one tool. Stops at the first step that fails. dotyard.conf comes last,
# so that "dotyard link" after a failure still knows whether the tool is required.
#   $1: the tool
# Exit code: 1 when a step failed.
archive_one_tool() {
  local tool="$1"
  # Before the links go, so that nothing has changed yet when this fails.
  if ! run_cmd mkdir -p "$DOTYARD_REPO/archive"; then
    log error "$tool: couldn't make archive/ in your dotfiles repo; nothing changed"
    return 1
  fi
  # Like unlink, but without removing the package and the clones.
  remove_all_links_of_tool "$tool" || return 1
  if ! run_cmd mv "$DOTYARD_REPO/config/$tool" "$DOTYARD_REPO/archive/$tool"; then
    log error "$tool: couldn't move config/$tool to archive/; dotyard link $tool sets it up again"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: moved config/$tool to archive/$tool in your dotfiles repo"
    print_result "To bring it back:"
    print_result "$(print_bring_back_command "$tool")"
  fi
  move_tool_to_config_list "$tool" none
}

# Removes the links of a tool as unlink does, and makes sure that they are gone:
# without its config, a link that stays would be broken.
#   $1: the tool
# Exit code: 1 when one is still there, after naming it.
remove_all_links_of_tool() {
  local tool="$1" source destination all_removed=true
  unlink_tool_configs "$tool" || return 1
  remove_old_folder_links "$tool"
  # In a dry run they are all still there.
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  # The functions above don't notice every failed command: Bash doesn't stop at
  # one inside an "if" or before "||".
  while IFS=$'\t' read -r source destination; do
    set_link_state "$source" "$destination"
    case "$LINK_STATE" in
      linked | linked-parent | injected | symlink | copied)
        log error "$tool: couldn't remove $(shown_destination_path "$destination"), so config/$tool stays; dotyard link $tool sets it up again"
        all_removed=false
        ;;
    esac
  done < <(list_tool_links "$tool")
  [[ $all_removed == true ]]
}

# Prints the command that brings an archived tool back. That is one move, so
# there is no dotyard command for it.
#   $1: the tool
print_bring_back_command() {
  # %q quotes a path with spaces, so that the line can be copied.
  printf 'mv %q %q && dotyard link %q\n' \
    "$DOTYARD_REPO/archive/$1" "$DOTYARD_REPO/config/$1" "$1"
}

# For update, before the pull: removes the links of the tools that were archived
# on another machine, and takes them off dotyard.conf. After the pull their
# configs are gone, and dotyard doesn't know the tools any more.
# Exit code: 1 when a link couldn't be removed.
put_away_tools_archived_elsewhere() {
  local tool
  local -a archived_tools=()
  while IFS= read -r tool; do
    # A tool that dotyard doesn't know here has no links that it knows of.
    if [[ -n $tool ]] && tool_exists "$tool" && tool_is_archived_upstream "$tool"; then
      archived_tools+=("$tool")
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ ${#archived_tools[@]} -eq 0 ]]; then
    return 0
  fi
  ask_sudo_password unlink "${archived_tools[@]}"
  for tool in "${archived_tools[@]}"; do
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, $tool is archived in the new commits: would remove its links and take it off dotyard.conf"
    else
      log info "$tool is archived in the new commits: removing its links and taking it off dotyard.conf"
    fi
    remove_all_links_of_tool "$tool" || return 1
    move_tool_to_config_list "$tool" none || return 1
  done
}

# Says whether a tool is archived in the commits that git fetch got.
#   $1: the tool
tool_is_archived_upstream() {
  # @{u} is git's name for the branch to pull from. The ./ makes the path start
  # at the dotfiles folder, also when that is a folder in a bigger repo.
  git -C "$DOTYARD_REPO" cat-file -e "@{u}:./archive/$1" 2>/dev/null &&
    ! git -C "$DOTYARD_REPO" cat-file -e "@{u}:./config/$1" 2>/dev/null
}
