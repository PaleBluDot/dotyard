# The archive command: puts away tools that the user no longer uses.
#
# It removes the links, moves the tool's config from config/ to archive/ in the
# dotfiles repo, and takes the tool off dotyard.conf. Nothing is deleted, the
# package and the clones stay, and nothing is committed. On the user's other
# machines, dotyard update removes the links before it gets the change.
#
# One rule keeps this safe: only a folder of plain files that git keeps as they are
# is moved. list_what_cannot_be_archived names everything else, and the user moves
# or removes that first.

# Runs dotyard archive.
#   $@: the tools
# Exit code: 1 when a tool can't be archived or the user says no, 2 without a
# tool name, or for an unknown tool.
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
  local tool ignored_places
  for tool in "$@"; do
    if tool_is_archived "$tool"; then
      if ! ignored_places="$(list_places_git_would_ignore "$tool" archive config)"; then
        log error "$tool: already archived, and git can't say which files it would keep in config/$tool"
        exit 1
      fi
      if [[ -n $ignored_places ]]; then
        log error "$tool: already archived. Before you bring it back, change the ignore rules that fit its place in config/:"
        show_file_names "$ignored_places"
        exit 1
      fi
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
  local files_in_the_way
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
  if ! files_in_the_way="$(list_what_cannot_be_archived "$tool")"; then
    log error "$tool: git can't say which files it keeps in config/$tool, so nothing changed"
    return 1
  fi
  if [[ -n $files_in_the_way ]]; then
    log error "$tool: only a folder of plain files that git keeps can be archived. Move or remove these, then run it again:"
    show_file_names "$files_in_the_way"
    return 1
  fi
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

# Shows names of files on the terminal and in the log file. Not through log: its
# errors also go to the system's journal, which other people can read.
#   $1: the names, one per line
show_file_names() {
  local file_name
  while IFS= read -r file_name; do
    set_text_without_control_characters "$file_name"
    printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS" >&2
    write_to_log_file "DEBUG" "  > $file_name"
  done <<<"$1"
}

# Prints everything of a tool that archive doesn't move, one per line, with the
# reason. Nothing when the tool can be archived. git puts quotes around a name with
# special characters, so a name can't break the lines or the terminal.
#   $1: the tool
# Exit code: 1 when git failed, also when the dotfiles repo isn't a git repo.
list_what_cannot_be_archived() {
  local tool="$1" config_path="$DOTYARD_REPO/config/$1"
  list_changed_system_files "$tool"
  # git can't say anything about a path behind a link.
  if [[ -L $DOTYARD_REPO/archive ]]; then
    echo "archive (a link)"
    return 0
  fi
  # git doesn't look behind a link, so it can't say more about this one either.
  if [[ -L $config_path ]]; then
    echo "config/$tool (a link)"
    return 0
  fi
  list_links_that_would_break "$tool"
  # In archive/ another ignore rule counts, or none: git add could then commit a
  # token.
  list_untracked_files "$tool" --ignored --exclude-standard |
    sed 's/$/ (ignored by git)/' || return 1
  # A filter, such as git-crypt, is set for a path. In another folder git add would
  # commit the file as plain text.
  safe_git -C "$DOTYARD_REPO" ls-files -z --cached --others --exclude-standard -- "config/$tool" |
    ask_git_about_files check-attr filter |
    sed -n -e '/: filter: unspecified$/d' -e '/: filter: unset$/d' -e 's/: filter: .*$/ (has a git filter)/p' || return 1
  # Mode 160000 is a submodule. Its path is also in .gitmodules.
  safe_git -C "$DOTYARD_REPO" ls-files --stage -- "config/$tool" |
    sed -n 's/^160000 [0-9a-f]* [0-3][[:space:]]\(.*\)$/\1 (a submodule)/p' || return 1
  # git doesn't show changes in these files, so they can differ from what it has. S is
  # skip-worktree, and a small letter is assume-unchanged.
  safe_git -C "$DOTYARD_REPO" ls-files -v -- "config/$tool" |
    sed -n 's/^[S[:lower:]] \(.*\)$/\1 (git skips changes in it; undo that with git update-index --no-skip-worktree --no-assume-unchanged)/p' || return 1
  # git can't commit the files of a git repo inside this one. It prints only the
  # folder of such a repo, with a / at the end.
  list_untracked_files "$tool" --exclude-standard |
    sed -n 's|/\("\{0,1\}\)$|\1 (a git repo of its own)|p' || return 1
  # The place it goes to, and the place it is in now for when it is brought back:
  # git can have a file that a rule fits, but wouldn't add it again.
  list_places_git_would_ignore "$tool" config archive || return 1
  list_places_git_would_ignore "$tool" config config || return 1
}

# Prints the links in config/ that would lead nowhere once a tool is in archive/, one
# per line: links in its folder to something that they don't reach from there, and
# links in other folders to this one. Leaves out links that are broken already.
#   $1: the tool
list_links_that_would_break() {
  local config_folder link_path link_target real_target place leads_to_tool goes_through_config
  config_folder="$(resolve_symlinks "$DOTYARD_REPO/config")"
  # -print0 and -d '': a name can have a line break in it.
  while IFS= read -r -d '' link_path; do
    [[ -e $link_path ]] || continue
    link_target="$(readlink "$link_path")"
    # A full path, or one that goes up and names config/ again, still leads to
    # config/ after the move. Any other one starts from where the link is.
    case "$link_target" in
      /* | *../config/*) goes_through_config=true ;;
      *) goes_through_config=false ;;
    esac
    if [[ $link_target != /* ]]; then
      link_target="$(dirname "$link_path")/$link_target"
    fi
    real_target="$(resolve_symlinks "$link_target")"
    # Something outside config/ is still there after the move.
    [[ $real_target == "$config_folder"/* ]] || continue
    leads_to_tool=false
    if [[ $real_target/ == "$config_folder/$1"/* ]]; then
      leads_to_tool=true
    fi
    place="${link_path#"$config_folder"/}"
    # Between two files of the tool only a path through config/ breaks. From the tool
    # to another one it is the other way around.
    if [[ $place == "$1"/* && $leads_to_tool != "$goes_through_config" ]]; then
      continue
    fi
    if [[ $place != "$1"/* && $leads_to_tool == false ]]; then
      continue
    fi
    set_text_without_control_characters "config/$place (a link to config/${real_target#"$config_folder"/})"
    echo "$TEXT_WITHOUT_CONTROL_CHARACTERS"
  done < <(find "$config_folder" -type l -print0)
}

# Asks git about files and prints its answers, one line for each file. git puts quotes
# around a name with special characters, such as a line break.
#
# git gets the names as arguments and nothing on standard input. A linked git config can
# set core.attributesFile or core.excludesFile to /dev/stdin: git would then read names
# from a list there as its own rules, and say nothing about those files.
#   $@: the git command with its options. It has to answer for every file
#   standard input: the paths in the repo, each with a zero byte after it
# Exit code: 1 when git failed, or didn't answer for every file.
ask_git_about_files() {
  # A command can only have so many arguments, so git gets this many files at a time.
  local files_at_a_time=200
  local file_path answers answer_count first_file
  local -a file_paths=() next_files=()
  while IFS= read -r -d '' file_path; do
    file_paths+=("$file_path")
  done
  for ((first_file = 0; first_file < ${#file_paths[@]}; first_file += files_at_a_time)); do
    next_files=("${file_paths[@]:first_file:files_at_a_time}")
    # Exit code 1 of check-ignore only means that no rule fits.
    answers="$(safe_git -C "$DOTYARD_REPO" "$@" -- "${next_files[@]}" </dev/null)" ||
      [[ $? -eq 1 ]] || return 1
    answer_count="$(printf '%s\n' "$answers" | wc -l)"
    # A file without an answer could have a filter that archive doesn't know of.
    [[ $answer_count -eq ${#next_files[@]} ]] || return 1
    printf '%s\n' "$answers"
  done
}

# Prints where git would ignore the files of a tool after a move, with the ignore
# rule: its file, line and text. git add would then only commit that the files are
# gone, and the user's other machines would lose them. One rule can fit every file,
# so this prints only the first file for each rule.
#   $1: the tool
#   $2: the folder the tool is in now: config or archive
#   $3: the folder it would be in
# Exit code: not 0 when git failed.
list_places_git_would_ignore() {
  local tool="$1" folder_now="$2" new_folder="$3" file_path
  # --no-index: also look at the rules for a file that git has already.
  # --non-matching: also answer for a file that no rule fits, so that the answers can be
  # counted.
  safe_git -C "$DOTYARD_REPO" ls-files -z --cached --others --exclude-standard -- "$folder_now/$tool" |
    while IFS= read -r -d '' file_path; do
      printf '%s\0' "$new_folder/${file_path#"$folder_now"/}"
    done |
    ask_git_about_files check-ignore --no-index --verbose --non-matching |
    awk -F '\t' '
      # No rule fits this file.
      $1 == "::" { next }
      # A rule that starts with ! takes the file back in.
      $1 ~ /^[^:]*:[0-9]+:!/ { next }
      !seen[$1]++ { print $NF " (git would ignore it there; change the rule " $1 ")" }'
}

# Prints the files in a tool's config that git doesn't have, one per line, as paths
# in the repo.
#   $1: the tool
#   $2 and on: more options for git ls-files, to print only some of them
# Exit code: not 0 when git failed.
list_untracked_files() {
  local tool="$1"
  shift
  # Not with --directory, which makes the list shorter: with --ignored it leaves out
  # ignored files in a folder that isn't ignored itself.
  safe_git -C "$DOTYARD_REPO" ls-files --others "$@" -- "config/$tool"
}

# Prints the system files of a tool that were changed after dotyard copied them,
# one per line. Unlink leaves such a file alone, and once the tool is archived
# nothing knows that the file came from dotyard.
#   $1: the tool
list_changed_system_files() {
  local tool="$1" source destination
  # Without this the file can be the system's own: dotyard never copied it.
  if ! tool_is_in_config "$tool"; then
    return 0
  fi
  while IFS=$'\t' read -r source destination; do
    set_link_state "$source" "$destination"
    # Only a system file can have this state.
    if [[ $LINK_STATE == differs ]]; then
      echo "$destination (differs from config/$source; dotyard link $tool copies it again)"
    fi
  done < <(list_tool_links "$tool")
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
  local tool="$1" archived_path="$DOTYARD_REPO/archive/$1"
  # Before the links go, so that nothing has changed yet when this fails.
  if ! run_cmd mkdir -p "$DOTYARD_REPO/archive"; then
    log error "$tool: couldn't make archive/ in your dotfiles repo; nothing changed"
    return 1
  fi
  # Like unlink, but without removing the package and the clones.
  remove_all_links_of_tool "$tool" || return 1
  # Again, because the user may have taken a while to answer the question. mv would
  # put the config inside a folder that is there.
  if [[ -e $archived_path || -L $archived_path ]]; then
    log error "$tool: archive/$tool is there now, so config/$tool stays; dotyard link $tool sets it up again"
    return 1
  fi
  if ! run_cmd mv "$DOTYARD_REPO/config/$tool" "$archived_path"; then
    log error "$tool: couldn't move config/$tool to archive/; dotyard link $tool sets it up again. If there is an incomplete archive/$tool, you can delete it once you see that config/$tool still has everything"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: moved config/$tool to archive/$tool in your dotfiles repo"
    print_result "To bring it back:"
    print_result "$(print_bring_back_command "$tool")"
  fi
  move_tool_to_config_list "$tool" none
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
# Exit code: 1 when there are files that the pull would leave behind, before
# anything changed, or when a link couldn't be removed.
put_away_tools_archived_elsewhere() {
  local tool
  local -a tools_to_put_away=()
  while IFS= read -r tool; do
    # A tool that dotyard doesn't know here has no links that it knows of.
    if [[ -n $tool ]] && tool_exists "$tool" && tool_is_archived_upstream "$tool"; then
      tools_to_put_away+=("$tool")
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ ${#tools_to_put_away[@]} -eq 0 ]]; then
    return 0
  fi
  for tool in "${tools_to_put_away[@]}"; do
    check_pull_leaves_nothing_behind "$tool" || return 1
  done
  ask_sudo_password unlink "${tools_to_put_away[@]}"
  for tool in "${tools_to_put_away[@]}"; do
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, $tool is archived in the new commits: would remove its links and take it off dotyard.conf"
    else
      log info "$tool is archived in the new commits: removing its links and taking it off dotyard.conf"
    fi
    remove_all_links_of_tool "$tool" || return 1
    check_no_backup_is_left "$tool" || return 1
    move_tool_to_config_list "$tool" none || return 1
  done
}

# Checks that the backups of a tool are back in their places, now that its links are
# gone. One that an earlier update couldn't put back would be forgotten after the
# pull.
#   $1: the tool
# Exit code: 1 when one is still there, after naming each of them.
check_no_backup_is_left() {
  local tool="$1" destination backup_path all_are_back=true
  # A dry run hasn't put them back.
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  while IFS=$'\t' read -r _ destination; do
    # The backup of a system file is in another place.
    backup_path="$HOME/$destination$BACKUP_SUFFIX"
    if [[ $destination != /* && (-e $backup_path || -L $backup_path) ]]; then
      log error "$tool: your backup is still at $(shorten_home_path "$backup_path"); put it back or move it away"
      all_are_back=false
    fi
  done < <(list_tool_links "$tool")
  [[ $all_are_back == true ]]
}

# Checks that a pull that archives a tool takes all of its files along. A file that
# git doesn't have stays behind in config/, and an ignore rule for it can be gone
# after the pull.
#   $1: the tool
# Exit code: 1 when one would stay behind, after naming it, or when git failed.
check_pull_leaves_nothing_behind() {
  local tool="$1" files_left_behind
  if ! files_left_behind="$(list_changed_system_files "$tool" && list_untracked_files "$tool")"; then
    log error "$tool: git can't say which files it keeps in config/$tool"
    return 1
  fi
  if [[ -n $files_left_behind ]]; then
    log error "$tool is archived in the new commits, and these files would stay behind. Move or remove them first:"
    show_file_names "$files_left_behind"
    return 1
  fi
}

# Says whether the commits that git fetch got archive a tool. Not when it was
# archived before those: then the user has brought it back here.
#   $1: the tool
tool_is_archived_upstream() {
  local common_commit
  # @{u} is git's name for the branch to pull from.
  common_commit="$(safe_git -C "$DOTYARD_REPO" merge-base HEAD '@{u}')" || return 1
  commit_has_path "$common_commit" "config/$1" &&
    commit_has_path '@{u}' "archive/$1" &&
    ! commit_has_path '@{u}' "config/$1"
}

# Says whether a commit has a file or folder.
#   $1: the commit
#   $2: its path in the dotfiles repo
commit_has_path() {
  # The ./ makes the path start at the dotfiles folder, also when that is a folder
  # in a bigger repo.
  safe_git -C "$DOTYARD_REPO" cat-file -e "$1:./$2" 2>/dev/null
}

# For update, after a failed pull: names the folders in archive/ that the new
# commits have too and that were never committed here. git doesn't replace those.
show_archived_folders_in_the_way() {
  local archived_path folder
  for archived_path in "$DOTYARD_REPO/archive"/*; do
    folder="archive/${archived_path##*/}"
    if commit_has_path '@{u}' "$folder" && ! commit_has_path HEAD "$folder"; then
      log error "$folder is in the new commits too, and yours isn't committed. Move it out of the repo, then run dotyard update again"
    fi
  done
}
