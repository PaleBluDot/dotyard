# Checks a backup before restore uses it: is it whole, and does it only have
# files where file-list.tsv says?

# Stops the run with exit code 1 when BACKUP_FOLDER isn't a finished backup of
# this user. Only looks at the folder itself.
check_backup_folder() {
  if [[ ! -d $BACKUP_FOLDER ]]; then
    log error "$BACKUP_FOLDER isn't a folder"
    exit 1
  fi
  # -O: it belongs to the user who runs this. After a reinstall the user can have
  # another number, and then nothing in the backup can be read.
  if [[ ! -O $BACKUP_FOLDER ]]; then
    local old_user_number
    old_user_number="$(ls -ldn "$BACKUP_FOLDER" | awk '{ print $3 }')"
    log error "$BACKUP_FOLDER belongs to user number $old_user_number, and you are $(id -u). When it is your backup, make it yours first: sudo find '$BACKUP_FOLDER' -user $old_user_number -exec chown -h $(id -u) {} +"
    exit 1
  fi
  if [[ ! -f $BACKUP_FOLDER/SHA256SUMS || ! -f $BACKUP_FOLDER/file-list.tsv ]]; then
    log error "$BACKUP_FOLDER isn't a finished dotyard backup: SHA256SUMS or file-list.tsv is missing"
    exit 1
  fi
}

# Stops the run with exit code 1 when a file in the backup was changed, added or
# removed after the backup was made.
check_backup_checksums() {
  local new_checksums changed_files
  log info "checking the backup"
  if ! new_checksums="$(print_backup_checksums)"; then
    log error "a file in the backup can't be read; nothing restored"
    exit 1
  fi
  # Making the list again and comparing also finds files that were added, or
  # lines missing from SHA256SUMS. sha256sum -c doesn't.
  if [[ $new_checksums == "$(cat "$BACKUP_FOLDER/SHA256SUMS")" ]]; then
    return 0
  fi
  # A line that is in only one of the two lists differs. Keep only its path.
  changed_files="$({
    printf '%s\n' "$new_checksums"
    cat "$BACKUP_FOLDER/SHA256SUMS"
  } | sort | uniq -u | sed 's/^[^ ]* *//' | sort -u)"
  log error "the backup is damaged or was changed; nothing restored. These files don't match SHA256SUMS:"
  show_file_names "$changed_files"
  exit 1
}

# Stops the run with exit code 1 when file-list.tsv doesn't name exactly what is
# in files/. Someone can change a backup and its checksums, for example to write
# outside the folders it came from with .. or a link. Those paths can't match:
# find makes the new list, never follows a link, and never prints a "..".
check_backup_file_list() {
  local new_file_list
  if ! new_file_list="$(print_file_list | cut -f 1,4-)"; then
    log error "a file in the backup can't be read; nothing restored"
    exit 1
  fi
  # Only the kind and the path: the names of the owners can differ on a new
  # system.
  if [[ $new_file_list != "$(cut -f 1,4- "$BACKUP_FOLDER/file-list.tsv")" ]]; then
    log error "file-list.tsv doesn't match what is in files/, so this backup was changed; nothing restored"
    exit 1
  fi
}
