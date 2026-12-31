# Puts the files of a backup back, one at a time.
#
# restore_listed_item decides about one line of file-list.tsv and restores it or
# skips it with a reason. cmd_restore calls it for every line.

# The user who runs this, and the home folder with its links followed. Set by
# cmd_restore, once, because they are needed for every file.
CURRENT_USER=""
REAL_HOME=""

# The answers of set_folder_problem and set_reason_to_skip, and the folder that the
# first one looked at last. Those two run for every file, so they set variables:
# a $(...) for each would make restoring thousands of files slow.
CHECKED_FOLDER=""
FOLDER_PROBLEM=""
REASON_TO_SKIP=""
ALREADY_THE_SAME=false

# What wasn't restored and why, one line each.
SKIPPED_IN_RESTORE=""

# How many files, folders and links were restored.
RESTORED_COUNT=0

# true when something should have been restored but failed.
RESTORE_FAILED=false

# true once the user said yes to restoring system files.
RESTORE_SYSTEM_FILES=false

# The folders this run made, one line each: needs root, permissions, path. They
# get their permissions at the end, because nothing can be put in a read-only
# folder.
FOLDERS_WITHOUT_PERMISSIONS=""

# Says whether something in the backup is a system file: it is outside the home
# folder, or it belonged to someone else. Those need root and a yes.
#   $1: its owner, as user:group
#   $2: its path
is_system_file_in_backup() {
  local owner="$1" path="$2"
  if [[ ${owner%%:*} != "$CURRENT_USER" ]]; then
    return 0
  fi
  case "$path" in
    "$REAL_HOME/"*) return 1 ;;
    *) return 0 ;;
  esac
}

# Adds one line to SKIPPED_IN_RESTORE.
#   $1: the path
#   $2: why it was skipped
skip_in_restore() {
  SKIPPED_IN_RESTORE+="  $1: $2"$'\n'
  log debug "skipped $1: $2"
}

# Says whether a file or link here is the same as in the backup: a file with the
# same content, or a link to the same place.
#   $1: file, folder or link   $2: its path   $3: true when it needs root
is_same_as_in_backup() {
  local kind="$1" path="$2" needs_root="$3"
  local copied_path="$BACKUP_FOLDER/files$path" link_target
  if [[ $kind == link ]]; then
    # readlink fails when there is no link here.
    link_target="$(run_with_sudo_if "$needs_root" readlink "$path")" &&
      [[ $link_target == "$(run_with_sudo_if "$needs_root" readlink "$copied_path")" ]]
  elif [[ $kind == file ]]; then
    run_with_sudo_if "$needs_root" cmp -s "$path" "$copied_path"
  else
    return 1
  fi
}

# Sets FOLDER_PROBLEM to why nothing can be put in a folder, or to nothing when it
# is fine.
#   $1: the folder   $2: true when looking in it needs root
set_folder_problem() {
  local folder="$1" needs_root="$2" nearest_folder
  # Files of one folder come after each other, so one check is enough for all.
  if [[ $CHECKED_FOLDER == "$needs_root $folder" ]]; then
    return 0
  fi
  CHECKED_FOLDER="$needs_root $folder"
  FOLDER_PROBLEM=""
  # A link above it would send the file to another place. backup saved the real
  # place, so on the same setup there is no link.
  nearest_folder="$(nearest_existing_path "$folder")"
  if [[ $(resolve_symlinks "$nearest_folder") != "$nearest_folder" ]]; then
    FOLDER_PROBLEM="a folder above it is a link now"
  elif [[ $DRY_RUN != true ]] && ! run_with_sudo_if "$needs_root" test -d "$folder"; then
    # Its folder was skipped. A dry run makes no folders, so it can't tell.
    FOLDER_PROBLEM="the folder it goes in isn't there"
  fi
}

# Compares one thing in the backup with what is in its place on this machine.
#   $1: file, folder or link   $2: its path   $3: true when it needs root
# Sets: REASON_TO_SKIP, empty when it can be restored, and ALREADY_THE_SAME, true
# when there is nothing to copy.
set_reason_to_skip() {
  local kind="$1" path="$2" needs_root="$3"
  local copied_path="$BACKUP_FOLDER/files$path" folder="${2%/*}"
  ALREADY_THE_SAME=false
  # A path such as /file has nothing left in front of its last slash.
  set_folder_problem "${folder:-/}" "$needs_root"
  REASON_TO_SKIP="$FOLDER_PROBLEM"
  if [[ -n $REASON_TO_SKIP ]]; then
    return 0
  fi

  if run_with_sudo_if "$needs_root" test -L "$path"; then
    if [[ $kind == link ]] && is_same_as_in_backup "$kind" "$path" "$needs_root"; then
      ALREADY_THE_SAME=true
    else
      REASON_TO_SKIP="there is a link in its place"
    fi
  elif ! run_with_sudo_if "$needs_root" test -e "$path"; then
    # Nothing in the way.
    return 0
  elif [[ $kind != file ]] || ! run_with_sudo_if "$needs_root" test -f "$path"; then
    REASON_TO_SKIP="there is something else in its place"
  elif [[ -n $DOTYARD_REPO ]] && is_inside_dotfiles_repo "$path"; then
    REASON_TO_SKIP="it is already in your dotfiles repo, where nothing is replaced"
  elif is_same_as_in_backup "$kind" "$path" "$needs_root"; then
    ALREADY_THE_SAME=true
  elif run_with_sudo_if "$needs_root" test "$path" -nt "$copied_path"; then
    REASON_TO_SKIP="the file here is newer"
  fi
}

# Makes a folder from the backup, for now only open to its owner.
#   $1: the path   $2: its owner, as user:group   $3: true when it needs root
# Exit code: 1 when that failed. Then the folder isn't there.
restore_folder() {
  local path="$1" owner="$2" needs_root="$3"
  run_with_sudo_if "$needs_root" mkdir -m 700 "$path" || return 1
  if [[ $needs_root == true ]] && ! run_with_sudo_if true chown "$owner" "$path"; then
    run_with_sudo_if true rmdir "$path"
    return 1
  fi
}

# Gives a restored file or link its owner and permissions.
#   $1: file or link      $2: the path   $3: its permissions
#   $4: its owner, as user:group         $5: true when it needs root
# Exit code: not 0 when that failed.
set_owner_and_permissions() {
  local kind="$1" path="$2" permissions="$3" owner="$4" needs_root="$5"
  # The user's own files are the user's already. -h: the link, not its target.
  if [[ $needs_root == true ]]; then
    run_with_sudo_if true chown -h "$owner" "$path" || return 1
  fi
  # After chown, which can take permissions away. A link has none of its own.
  if [[ $kind != link ]]; then
    run_with_sudo_if "$needs_root" chmod "$permissions" "$path"
  fi
}

# Restores a file or a link. It is made under another name and gets its owner and
# permissions there, so a half or readable copy is never in the real place.
#   $1: file or link      $2: the path   $3: its permissions
#   $4: its owner, as user:group         $5: true when it needs root
# Exit code: 1 when that failed. Then nothing changed.
restore_file_or_link() {
  local kind="$1" path="$2" permissions="$3" owner="$4" needs_root="$5"
  local unfinished_path="$path.dotyard-unfinished"
  # One that is left from a run that was stopped would be in the way. Without this
  # check, cp could write through a link with that name.
  if run_with_sudo_if "$needs_root" test -e "$unfinished_path" ||
    run_with_sudo_if "$needs_root" test -L "$unfinished_path"; then
    run_with_sudo_if "$needs_root" rm -f "$unfinished_path" || return 1
  fi
  if run_with_sudo_if "$needs_root" cp -pP "$BACKUP_FOLDER/files$path" "$unfinished_path" &&
    set_owner_and_permissions "$kind" "$unfinished_path" "$permissions" "$owner" "$needs_root" &&
    run_with_sudo_if "$needs_root" mv -f "$unfinished_path" "$path"; then
    return 0
  fi
  run_with_sudo_if "$needs_root" rm -f "$unfinished_path" || true
  return 1
}

# Restores one line of file-list.tsv, or skips it. In a dry run it only says so.
#   $1: file, folder or link   $2: its permissions
#   $3: its owner, as user:group   $4: its path
restore_listed_item() {
  local kind="$1" permissions="$2" owner="$3" path="$4"
  local needs_root=false
  # A folder that is there keeps the permissions it has.
  if [[ $kind == folder && -d $path ]]; then
    return 0
  fi
  if is_system_file_in_backup "$owner" "$path"; then
    needs_root=true
    if [[ $RESTORE_SYSTEM_FILES != true ]]; then
      skip_in_restore "$path" "you didn't say yes to system files"
      return 0
    fi
  fi
  set_reason_to_skip "$kind" "$path" "$needs_root"
  if [[ -n $REASON_TO_SKIP ]]; then
    skip_in_restore "$path" "$REASON_TO_SKIP"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    if [[ $ALREADY_THE_SAME == true ]]; then
      return 0
    fi
    print_result "  restore $path ($owner, $permissions)"
    return 0
  fi

  if [[ $kind == folder ]]; then
    if restore_folder "$path" "$owner" "$needs_root"; then
      FOLDERS_WITHOUT_PERMISSIONS+="$needs_root"$'\t'"$permissions"$'\t'"$path"$'\n'
      RESTORED_COUNT=$((RESTORED_COUNT + 1))
      return 0
    fi
  elif [[ $ALREADY_THE_SAME == true ]]; then
    # Nothing to copy, as when restore runs a second time.
    if set_owner_and_permissions "$kind" "$path" "$permissions" "$owner" "$needs_root"; then
      return 0
    fi
  elif restore_file_or_link "$kind" "$path" "$permissions" "$owner" "$needs_root"; then
    RESTORED_COUNT=$((RESTORED_COUNT + 1))
    return 0
  fi
  RESTORE_FAILED=true
  skip_in_restore "$path" "restoring it failed; does its owner $owner exist here?"
}

# Gives the folders this run made the permissions from the backup.
set_permissions_of_new_folders() {
  local needs_root permissions path
  while IFS=$'\t' read -r needs_root permissions path; do
    # The list ends with an empty line.
    [[ -n $path ]] || continue
    if ! run_with_sudo_if "$needs_root" chmod "$permissions" "$path"; then
      RESTORE_FAILED=true
      log error "couldn't set the permissions of $path to $permissions"
    fi
  done <<<"$FOLDERS_WITHOUT_PERMISSIONS"
}
