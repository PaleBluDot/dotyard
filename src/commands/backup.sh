# The backup command: dotyard backup <folder>.
#
# Copies what backup.conf in the dotfiles repo lists to a new folder, with
# checksums and a guide for putting it back. restore.sh is the other half.

# Shows what a backup would copy, for --dry-run. Changes nothing.
show_backup_plan() {
  local path command_name
  log info "dry run, would make a backup in $BACKUP_FOLDER"
  for path in ${PATHS_TO_BACK_UP[@]+"${PATHS_TO_BACK_UP[@]}"}; do
    print_result "  copy $path"
  done
  for command_name in ${COMMANDS_TO_BACK_UP[@]+"${COMMANDS_TO_BACK_UP[@]}"}; do
    print_result "  save the output of $command_name"
  done
  if [[ $BACKUP_NEEDS_ROOT == true && $EUID -ne 0 ]]; then
    log info "some of these files aren't yours: a real run asks for sudo"
  fi
  log info "dry run: whether that drive can keep permissions and links isn't checked"
}

# Makes a backup.
#   $1: the folder for it. It has to be new or empty.
# Exit code: 1 when nothing was backed up or the backup isn't complete, 2 for
# wrong arguments.
cmd_backup() {
  local path index checksums result=0
  if [[ $# -ne 1 || -z $1 ]]; then
    log error "backup needs one folder, such as: dotyard backup /mnt/drive/laptop"
    exit 2
  fi
  # Everything this run makes is for the user only.
  umask 077
  set_stat_options
  BACKUP_FOLDER="$(print_real_path "$1")"
  check_backup_destination
  read_backup_list

  if [[ $DRY_RUN == true ]]; then
    show_backup_plan
    return 0
  fi

  if [[ $BACKUP_NEEDS_ROOT == true ]]; then
    ask_sudo_for_backup_files "some of the files to back up aren't yours"
  fi
  stop_at_line_breaks_in_names
  create_backup_folder

  # A failure doesn't stop the rest: most of a backup is better than none.
  for path in ${PATHS_TO_BACK_UP[@]+"${PATHS_TO_BACK_UP[@]}"}; do
    copy_one_path "$path" || result=1
  done
  for ((index = 0; index < ${#COMMANDS_TO_BACK_UP[@]}; index++)); do
    save_command_output "${COMMANDS_TO_BACK_UP[index]}" "${COMMAND_LINES_TO_BACK_UP[index]}" || result=1
  done

  log info "writing the checksums"
  print_file_list >"$BACKUP_FOLDER/file-list.tsv"
  print_restore_guide >"$BACKUP_FOLDER/RESTORE.md"
  # Written last and in one go, because SHA256SUMS means the backup is finished.
  checksums="$(print_backup_checksums)"
  printf '%s\n' "$checksums" >"$BACKUP_FOLDER/SHA256SUMS"

  log warn "this backup holds passwords and keys as plain text. Only you can open the folder, but anyone who has the drive can get in: keep it somewhere safe"
  if [[ $result -ne 0 ]]; then
    log error "the backup in $BACKUP_FOLDER is NOT complete; see the messages above"
    exit 1
  fi
  log success "backup made: $BACKUP_FOLDER (RESTORE.md in it says how to put it back)"
}
