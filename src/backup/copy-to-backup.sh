# Fills a backup folder: checks and makes the folder, copies the files, and saves
# the output of commands. cmd_backup calls these in order.

# Stops the run with exit code 1 when BACKUP_FOLDER can't be used: it is in the
# dotfiles repo, or it has something in it. Changes nothing.
check_backup_destination() {
  local folder_content
  if path_has_dot_folders "$BACKUP_FOLDER"; then
    log error "$BACKUP_FOLDER can't have . or .. in it"
    exit 1
  fi
  # A backup holds passwords. In the repo they would end up on GitHub.
  if [[ -n $DOTYARD_REPO ]] && is_inside_dotfiles_repo "$BACKUP_FOLDER"; then
    log error "$BACKUP_FOLDER is inside your dotfiles repo; use a folder somewhere else"
    exit 1
  fi
  if [[ ! -e $BACKUP_FOLDER ]]; then
    return 0
  fi
  if [[ ! -d $BACKUP_FOLDER ]] || ! folder_content="$(ls -A "$BACKUP_FOLDER" 2>/dev/null)"; then
    log error "$BACKUP_FOLDER isn't a folder you can read"
    exit 1
  fi
  if [[ -n $folder_content ]]; then
    log error "$BACKUP_FOLDER isn't empty; name a new folder, such as $BACKUP_FOLDER/$(print_short_hostname)"
    exit 1
  fi
}

# Tries out whether files in BACKUP_FOLDER keep their permissions, links and,
# when the backup needs root, their owner. FAT and exFAT drives don't. The test
# files are removed again.
# Exit code: 1 when something isn't kept.
backup_folder_keeps_file_details() {
  local test_file="$BACKUP_FOLDER/permission-test" result=0
  # Two different permissions: a drive that shows the same for every file can
  # be right about one of them, but not about both.
  if ! touch "$test_file" 2>/dev/null ||
    ! chmod 640 "$test_file" 2>/dev/null ||
    [[ $(ls -l "$test_file") != -rw-r-----* ]] ||
    ! chmod 751 "$test_file" 2>/dev/null ||
    [[ $(ls -l "$test_file") != -rwxr-x--x* ]] ||
    ! ln -s permission-test "$test_file-link" 2>/dev/null ||
    [[ ! -L $test_file-link ]]; then
    result=1
  elif [[ $BACKUP_NEEDS_ROOT == true ]]; then
    # User 1 is never the user who runs this. ls -n prints owners as numbers.
    if ! run_with_sudo_if true chown 1:1 "$test_file" 2>/dev/null ||
      [[ $(ls -ln "$test_file" | awk '{ print $3 ":" $4 }') != 1:1 ]]; then
      result=1
    fi
  fi
  rm -f "$test_file" "$test_file-link" || true
  return "$result"
}

# Makes BACKUP_FOLDER, readable only by the user. Stops the run with exit code 1
# when that isn't possible or the drive can't hold a backup.
create_backup_folder() {
  local folder_is_new=false
  if [[ ! -d $BACKUP_FOLDER ]]; then
    folder_is_new=true
    if ! mkdir -p "$BACKUP_FOLDER"; then
      log error "can't make $BACKUP_FOLDER"
      exit 1
    fi
  fi
  if ! backup_folder_keeps_file_details; then
    # rmdir only removes an empty folder, so it can't take anything with it.
    if [[ $folder_is_new == true ]]; then
      rmdir "$BACKUP_FOLDER" || true
    fi
    log error "$BACKUP_FOLDER can't keep permissions, owners or links, as on a FAT or exFAT drive; use a drive with a Linux or macOS file system"
    exit 1
  fi
  if ! chmod 700 "$BACKUP_FOLDER"; then
    log error "$BACKUP_FOLDER isn't yours, so it can't be made private; use a new folder"
    exit 1
  fi
  mkdir "$BACKUP_FOLDER/files"
}

# Makes the folders above a path in files/, with the permissions of the real
# ones, and their owner when the backup needs root.
#   $1: the path on this machine
# Exit code: not 0 when a folder can't be made.
create_parent_folders_in_backup() {
  local real_folder copied_folder permissions user_number group_number unused_field
  real_folder="$(dirname "$1")"
  copied_folder="$BACKUP_FOLDER/files$real_folder"
  if [[ $real_folder == / ]] || run_with_sudo_if "$BACKUP_NEEDS_ROOT" test -d "$copied_folder"; then
    return 0
  fi
  # First the folder above this one.
  create_parent_folders_in_backup "$real_folder" || return 1
  run_with_sudo_if "$BACKUP_NEEDS_ROOT" mkdir "$copied_folder" || return 1

  IFS=$'\t' read -r permissions unused_field user_number unused_field group_number unused_field \
    < <(run_with_sudo_if "$BACKUP_NEEDS_ROOT" stat "$STAT_OPTION" "$STAT_FORMAT" "$real_folder") || return 1
  if [[ $BACKUP_NEEDS_ROOT == true ]]; then
    run_with_sudo_if true chown "$user_number:$group_number" "$copied_folder" || return 1
  fi
  # After chown, because chown can take permissions away.
  run_with_sudo_if "$BACKUP_NEEDS_ROOT" chmod "$permissions" "$copied_folder"
}

# Copies one path, with everything in it, to files/.
#   $1: the path
# Exit code: 1 when it, or a part of it, couldn't be copied.
copy_one_path() {
  local path="$1"
  # -L as well: a link to nothing doesn't "exist".
  if ! run_with_sudo_if "$BACKUP_NEEDS_ROOT" test -e "$path" &&
    ! run_with_sudo_if "$BACKUP_NEEDS_ROOT" test -L "$path"; then
    report_missing_from_backup "$path: it isn't on this machine"
    return 0
  fi
  log info "copying $(shorten_home_path "$path")"
  # -p keeps permissions, times and owner. -P copies links as links. -f replaces
  # a read-only file that another path on the list already copied. The folder
  # above it is the destination, so the same folder twice doesn't end up inside
  # itself.
  if ! create_parent_folders_in_backup "$path" ||
    ! run_with_sudo_if "$BACKUP_NEEDS_ROOT" cp -fpPR "$path" "$BACKUP_FOLDER/files$(dirname "$path")/"; then
    report_missing_from_backup "$path: copying it failed, so all or a part of it is missing"
    return 1
  fi
}

# Shows every command line from backup.conf in full. backup.conf is in the dotfiles
# repo, which somebody else can have made. Only on the terminal and not in the log
# file, because a command line can have a password in it.
show_backup_commands() {
  local index shown_line
  for ((index = 0; index < ${#COMMANDS_TO_BACK_UP[@]}; index++)); do
    # Some characters hide or turn around a part of the line on the terminal. So
    # every byte that isn't plain ASCII, from the space to ~, becomes a question
    # mark. LC_ALL=C: tr then works with bytes, the same way on every system.
    shown_line="$(printf '  save the output of %s: %s' "${COMMANDS_TO_BACK_UP[index]}" "${COMMAND_LINES_TO_BACK_UP[index]}" |
      LC_ALL=C tr -c ' -~' '?')"
    printf '%s\n' "$shown_line"
  done
}

# Shows the commands that this backup runs, and asks once whether that is fine.
# There is no question with --force, and none without a terminal: a timer can
# start a backup, and nobody is there to answer.
# Stops the run with exit code 1 when the answer is no.
confirm_backup_commands() {
  local list_title="backup.conf in your dotfiles repo runs these commands:"
  if [[ ${#COMMANDS_TO_BACK_UP[@]} -eq 0 ]]; then
    return 0
  fi
  if [[ $FORCE == true ]] || ! has_terminal; then
    log info "$list_title"
    show_backup_commands
    return 0
  fi
  # To the terminal itself, where the question goes too. Otherwise the user would
  # not see the commands when the output goes to a file.
  printf '%s\n' "$list_title" >/dev/tty
  show_backup_commands >/dev/tty
  if ! ask_yes_or_no "Run them and make the backup?"; then
    log error "nothing was backed up; remove the commands you don't want from backup.conf, then run backup again"
    exit 1
  fi
}

# Runs one command from backup.conf and saves its output in commands/. What the
# command prints as errors goes to the terminal, and its output not to the log:
# it can hold passwords.
#   $1: the name of the output, as <tool>/<name>
#   $2: the command
# Exit code: 1 when the command failed. Its half output is removed.
save_command_output() {
  local output_file="$BACKUP_FOLDER/commands/$1" command_line="$2"
  log info "saving the output of $1"
  mkdir -p "$(dirname "$output_file")"
  # pipefail: "pg_dump | gzip" also fails when only pg_dump does.
  if ! bash -o pipefail -c "$command_line" >"$output_file" </dev/null; then
    rm -f "$output_file"
    report_missing_from_backup "the output of $1: the command failed"
    return 1
  fi
}

# Stops the run with exit code 1 when a file name has a line break in it. Such a
# name can't go into file-list.tsv, which has one line for each file.
stop_at_line_breaks_in_names() {
  local path found_name
  for path in ${PATHS_TO_BACK_UP[@]+"${PATHS_TO_BACK_UP[@]}"}; do
    # || true: a path that is gone or can't be read is reported while copying.
    found_name="$(run_with_sudo_if "$BACKUP_NEEDS_ROOT" find "$path" -name $'*\n*' -print 2>/dev/null)" || true
    if [[ -n $found_name ]]; then
      log error "can't back up a name with a line break in it; rename or remove it first: $found_name"
      exit 1
    fi
  done
}
