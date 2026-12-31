# The restore command: dotyard restore <folder>.
#
# Checks a backup that backup.sh made, and puts its files back where they were.
# Meant for a new system, before dotyard link.

# Shows the system files in the backup and asks whether to restore them. Sets
# RESTORE_SYSTEM_FILES. A dry run acts as if the answer is yes.
ask_about_system_files() {
  local kind permissions owner path system_files=""
  while IFS=$'\t' read -r kind permissions owner path; do
    # Folders that are there already, such as /etc, stay as they are.
    if [[ $kind == folder && -d $path ]]; then
      continue
    fi
    if is_system_file_in_backup "$owner" "$path"; then
      system_files+="  $path ($owner, $permissions)"$'\n'
    fi
  done <"$BACKUP_FOLDER/file-list.tsv"
  if [[ -z $system_files ]]; then
    return 0
  fi

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask before restoring files that aren't yours or are outside your home folder"
    RESTORE_SYSTEM_FILES=true
    return 0
  fi
  print_always "These files aren't yours or are outside your home folder:"
  print_always_lines "${system_files%$'\n'}"
  if ask_yes_or_no "Restore them too, except where the file here is newer?"; then
    RESTORE_SYSTEM_FILES=true
    ask_sudo_for_backup_files "restoring system files"
  fi
}

# Prints what was restored, what was skipped, and what is left to do by hand.
print_restore_report() {
  if [[ $DRY_RUN != true ]]; then
    log success "restored $RESTORED_COUNT files, folders and links"
  fi
  if [[ -n $SKIPPED_IN_RESTORE ]]; then
    log warn "skipped; the copies are in $BACKUP_FOLDER/files:"
    show_file_names "${SKIPPED_IN_RESTORE%$'\n'}"
  fi
  if [[ -d $BACKUP_FOLDER/commands ]]; then
    log info "load the saved output of commands, such as database dumps, yourself: $BACKUP_FOLDER/commands"
  fi
}

# Restores a backup.
#   $1: the folder that dotyard backup made
# Exit code: 1 when the backup is refused or something failed, 2 for wrong
# arguments. Skipped files alone don't count as a failure.
cmd_restore() {
  local kind permissions owner path
  if [[ $# -ne 1 || -z $1 ]]; then
    log error "restore needs the folder of one backup, such as: dotyard restore /mnt/drive/laptop"
    exit 2
  fi
  umask 077
  set_stat_options
  CURRENT_USER="$(id -un)"
  REAL_HOME="$(resolve_symlinks "$HOME")"
  BACKUP_FOLDER="$(print_real_path "$1")"
  check_backup_folder

  if [[ $DRY_RUN == true ]]; then
    log info "dry run: the checksums aren't checked, because that can need sudo"
  else
    if has_files_of_others "$BACKUP_FOLDER"; then
      BACKUP_NEEDS_ROOT=true
      ask_sudo_for_backup_files "some of the files in the backup aren't yours"
    fi
    check_backup_checksums
    check_backup_file_list
  fi

  ask_about_system_files
  while IFS=$'\t' read -r kind permissions owner path; do
    restore_listed_item "$kind" "$permissions" "$owner" "$path"
  done <"$BACKUP_FOLDER/file-list.tsv"
  set_permissions_of_new_folders

  print_restore_report
  if [[ $RESTORE_FAILED == true ]]; then
    exit 1
  fi
}
