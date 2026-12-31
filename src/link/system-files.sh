# Copies config files to places outside the home folder, such as /etc.
#
# These are copies owned by root instead of links. A file that was in the way
# is backed up and put back by unlink. A copied systemd unit is turned on.

# Where a system file that was in the way is kept. Not next to the file itself:
# in a folder with hooks, the system would run the backup too.
SYSTEM_BACKUP_DIR="/var/lib/dotyard/backup"

# Prints the state of a system file before it is changed. Looks as root when the
# user can't see the file. Only in a dry run, which never uses sudo, it can still
# be hidden.
#   $1: the source, a path in config/
#   $2: the full path of the file
print_state_before_change() {
  local source_path state
  source_path="$(config_source_path "$1")"
  state="$(print_system_file_state "$source_path" "$2")"
  if [[ $state == hidden && $DRY_RUN != true ]]; then
    state="$(print_system_file_state "$source_path" "$2" true)"
  fi
  echo "$state"
}

# Puts a copy of a config in its place outside the home folder.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
# Exit code: 1 when the copy isn't in place afterwards.
install_system_file() {
  local tool="$1" source="$2" destination_path="$3" source_path state
  local filled_file="" is_in_place=true
  source_path="$(config_source_path "$source")"
  if [[ ! -f $source_path ]]; then
    log error "$tool: source config/$source doesn't exist"
    return 1
  fi
  state="$(print_state_before_change "$source" "$destination_path")"
  log debug "$tool: $destination_path is $state"

  case "$state" in
    copied)
      log unchanged "$tool: already in place: $destination_path (root-owned copy)"
      # It can still be turned off.
      enable_systemd_unit "$tool" "$source" "$destination_path"
      return 0
      ;;
    folder)
      log warn "$tool: $destination_path is a folder; left it alone"
      return 1
      ;;
    hidden)
      log info "dry run, can't check $destination_path: only root can look in its folder"
      return 0
      ;;
    differs)
      ask_to_replace_system_file "$tool" "$source" "$destination_path" || return 1
      ;;
  esac

  # Before anything in the system is touched: the temporary folder can be full.
  if [[ $DRY_RUN != true ]]; then
    if ! filled_file="$(mktemp)" || ! print_filled_system_file "$source_path" >"$filled_file"; then
      rm -f "$filled_file"
      log error "$tool: couldn't write a temporary file for $destination_path (is ${TMPDIR:-/tmp} full?); left it alone"
      return 1
    fi
  fi
  if [[ $state == differs ]] && ! back_up_system_file "$tool" "$source" "$destination_path"; then
    is_in_place=false
  elif ! copy_system_file "$tool" "$source" "$destination_path" "$filled_file"; then
    is_in_place=false
  fi
  if [[ -n $filled_file ]]; then
    rm -f "$filled_file"
  fi
  [[ $is_in_place == true ]]
}

# Asks whether a system file that differs from the repo may be replaced. Doesn't
# ask with --force or in a dry run.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the file
# Exit code: 1 when it may not.
ask_to_replace_system_file() {
  local tool="$1" source="$2" destination_path="$3" backup_note
  if [[ $FORCE == true ]]; then
    return 0
  fi
  # The same choice as in back_up_system_file.
  backup_note="the old one is kept in $SYSTEM_BACKUP_DIR"
  if system_file_has_backup "$destination_path" && system_file_is_older_version "$source" "$destination_path"; then
    backup_note="it is an older version from your repo"
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: $destination_path differs from the repo. Replace it ($backup_note)?"
    return 0
  fi
  if ! ask_yes_or_no "$tool: $destination_path differs from the repo. Replace it ($backup_note)?"; then
    log warn "$tool: left $destination_path alone"
    return 1
  fi
}

# Runs a test on a path, as root when the user can't look in its folder.
#   $1: the test, such as -e
#   $2: the full path
# Exit code: 1 when it isn't true, and in a dry run also when only root can look.
test_system_path() {
  local look_as_root=false
  if system_path_is_hidden "$2"; then
    look_as_root=true
  fi
  run_with_sudo_if "$look_as_root" test "$1" "$2"
}

# Says whether the backup folder has a file for this path. A link to nothing
# counts too.
#   $1: the full path of the system file
system_file_has_backup() {
  test_system_path -e "$SYSTEM_BACKUP_DIR$1" || test_system_path -L "$SYSTEM_BACKUP_DIR$1"
}

# Says whether root confirms that nothing is at a path. Needed before something is
# written there or given up on: when sudo itself fails, system_file_has_backup says that
# there is no backup. Never call it in a dry run.
#   $1: the full path
# Exit code: not 0 when something is there, or when sudo failed.
root_finds_nothing_at() {
  run_with_sudo_if true test ! -e "$1" && run_with_sudo_if true test ! -L "$1"
}

# Says whether a system file is the same as an older version of its config, from any
# commit in the dotfiles repo. Then nobody changed it since, and nothing is lost
# without it. That alone doesn't prove that dotyard put it there.
#   $1: the source, a path in config/
#   $2: the full path of the file
system_file_is_older_version() {
  local source="$1" destination_path="$2" look_as_root=false
  local installed_checksum commit version_checksum
  if test_system_path -L "$destination_path"; then
    return 1
  fi
  if system_path_is_hidden "$destination_path"; then
    look_as_root=true
  fi
  installed_checksum="$(print_system_file_checksum "$destination_path" "$look_as_root")" || return 1
  while IFS= read -r commit; do
    # Only a normal file. For a submodule, git would ask a server for its commit, with
    # a program from the config. A commit that deleted the file has nothing here.
    if [[ $(safe_git -C "$DOTYARD_REPO" ls-tree "$commit" -- "config/$source" 2>/dev/null </dev/null) != 100*" blob "* ]]; then
      continue
    fi
    version_checksum="$(safe_git -C "$DOTYARD_REPO" cat-file blob "$commit:config/$source" 2>/dev/null </dev/null |
      print_filled_system_file /dev/stdin | calculate_sha256)" || continue
    if [[ $version_checksum == "$installed_checksum" ]]; then
      return 0
    fi
  done < <(safe_git -C "$DOTYARD_REPO" log --format=%H -- "config/$source" 2>/dev/null)
  return 1
}

# Copies a system file to the backup folder. The first backup always stays: that is
# the file from before dotyard. A file that was edited after that goes next to it,
# with .edited- and a number after its name.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the file
# Exit code: 1 when there is no backup afterwards. The file must then stay.
back_up_system_file() {
  local tool="$1" source="$2" destination_path="$3" backup_path="$SYSTEM_BACKUP_DIR$3"
  local number=1 was_edited=false
  if system_file_has_backup "$destination_path"; then
    # The repo still has this one.
    if system_file_is_older_version "$source" "$destination_path"; then
      return 0
    fi
    was_edited=true
    while system_file_has_backup "$destination_path.edited-$number"; do
      number=$((number + 1))
    done
    backup_path+=".edited-$number"
  fi
  if ! run_cmd_as_root mkdir -p "$(dirname "$backup_path")"; then
    log error "$tool: couldn't make the backup folder for $destination_path; left the file alone"
    return 1
  fi
  # Other users can't look in the file's own folder, so not in this one either.
  if system_path_is_hidden "$destination_path" && ! run_cmd_as_root chmod 700 "$(dirname "$backup_path")"; then
    log error "$tool: couldn't close the backup folder for $destination_path; left the file alone"
    return 1
  fi
  if [[ $DRY_RUN != true ]] && ! root_finds_nothing_at "$backup_path"; then
    log error "$tool: couldn't check that $backup_path is free; left $destination_path alone"
    return 1
  fi
  # -p keeps the owner and permissions, for when unlink puts the file back. -P
  # copies a link as a link.
  if ! run_cmd_as_root cp -pP "$destination_path" "$backup_path"; then
    # Half a backup would count as a good one in the next run.
    run_cmd_as_root rm -f "$backup_path" || true
    log error "$tool: couldn't back up $destination_path; left it alone"
    return 1
  fi
  if [[ $was_edited == true && $DRY_RUN != true ]]; then
    log warn "$tool: $destination_path was changed since dotyard copied it; that version is now at $backup_path"
  fi
}

# Writes the copy, owned by root, and turns it on when it is a systemd unit.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
#   $4: the file with the content. Empty in a dry run.
# Exit code: 1 when it failed.
copy_system_file() {
  local tool="$1" source="$2" destination_path="$3" filled_file="$4"
  local permissions=644 new_file="$3.dotyard-$$" backup_note=""
  if [[ -x $(config_source_path "$source") ]]; then
    permissions=755
  fi
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy config/$source to $destination_path (root-owned, $permissions)"
    reload_and_enable_systemd_unit "$tool" "$source" "$destination_path"
    return 0
  fi

  # Written next to its place first and then moved, so that a full disk never leaves
  # half a file there. 0 is root's number. Its group has another name on macOS.
  if ! run_cmd_as_root mkdir -p "$(dirname "$destination_path")" ||
    ! run_cmd_as_root install -o 0 -g 0 -m "$permissions" "$filled_file" "$new_file"; then
    run_cmd_as_root rm -f "$new_file" || true
    log error "$tool: copying $destination_path failed; nothing in its place was changed"
    return 1
  fi
  # Take a link away first: when it leads to a folder, mv would go inside that.
  if test_system_path -L "$destination_path"; then
    run_cmd_as_root rm -f "$destination_path" || true
  fi
  if ! run_cmd_as_root mv -f "$new_file" "$destination_path"; then
    run_cmd_as_root rm -f "$new_file" || true
    if system_file_has_backup "$destination_path"; then
      backup_note="; the file from before dotyard is at $SYSTEM_BACKUP_DIR$destination_path"
    fi
    log error "$tool: copying $destination_path failed$backup_note"
    return 1
  fi
  log success "$tool: copied $destination_path (root-owned, $permissions)"
  reload_and_enable_systemd_unit "$tool" "$source" "$destination_path"
}

# Says whether a path is a systemd unit, on a system that has systemd.
#   $1: the full path
is_systemd_file() {
  [[ $1 == /etc/systemd/* ]] && command -v systemctl >/dev/null 2>&1
}

# After a unit was copied: makes systemd read it, and turns it on. Does nothing
# for other files. A container has no running systemd: that is only a warning.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
reload_and_enable_systemd_unit() {
  local tool="$1" source="$2" destination_path="$3"
  if ! is_systemd_file "$destination_path"; then
    return 0
  fi
  if ! run_cmd_as_root systemctl daemon-reload; then
    log warn "$tool: systemctl daemon-reload failed (no running systemd?)"
    return 0
  fi
  enable_systemd_unit "$tool" "$source" "$destination_path"
}

# Turns on a systemd unit that has an [Install] part and isn't on yet. Does
# nothing for other files.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
enable_systemd_unit() {
  local tool="$1" source="$2" destination_path="$3" unit
  if ! is_systemd_file "$destination_path"; then
    return 0
  fi
  unit="$(basename "$destination_path")"
  set_link_kind "$source" "$destination_path"
  if [[ $LINK_IS_SYSTEMD_UNIT != true ]] || systemctl is-enabled --quiet "$unit" 2>/dev/null; then
    return 0
  fi
  if run_cmd_as_root systemctl enable --now "$unit"; then
    log success "$tool: enabled $unit"
  else
    log warn "$tool: couldn't enable $unit"
  fi
}

# Says that unlink leaves a system file that isn't the same as in the repo.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the file
#   $4: its state: differs or folder
#   $5: true when it has a backup
# Exit code: 1 when it can be dotyard's copy, so that the tool isn't finished. 0 when
# dotyard never copied it.
report_system_file_stays() {
  local tool="$1" source="$2" destination_path="$3" state="$4" has_backup="$5"
  local message="$tool: $destination_path differs from config/$source, so it stays" source_is_gone=false
  # As for an archived tool. dotyard link can't do anything for it then.
  if [[ ! -e $(config_source_path "$source") ]]; then
    source_is_gone=true
    message="$tool: $destination_path stays, because config/$source isn't in your repo any more to compare it with"
  fi
  if [[ $state == folder ]]; then
    message="$tool: $destination_path is a folder, so it stays"
  fi
  if [[ $has_backup == true ]]; then
    message+="; your file from before dotyard is at $SYSTEM_BACKUP_DIR$destination_path"
  elif ! tool_is_in_config "$tool"; then
    log warn "$message"
    return 0
  fi
  if [[ $state == differs && $has_backup != true ]] && system_file_is_older_version "$source" "$destination_path"; then
    # Only safe because the repo still has this text: an edited file can be the only copy.
    # %q quotes a path with spaces, so that the command can be copied.
    message+=". If dotyard put it there, remove it yourself with: sudo rm $(printf '%q' "$destination_path")"
  elif [[ $source_is_gone == true ]]; then
    message+=". Move $destination_path to another place yourself, then run dotyard unlink $tool"
    if [[ $has_backup == true ]]; then
      message+=", which puts your file from before dotyard back"
    fi
  elif [[ $state == differs ]]; then
    message+=". To undo it, run dotyard link $tool first: that keeps a copy when it was edited"
  fi
  log error "$message"
  return 1
}

# Puts the file from before dotyard back when dotyard's copy is gone already, as when the
# user deleted it. Everything in the backup folder comes from dotyard, so this is safe.
#   $1: the tool
#   $2: the full path of the copy
# Exit code: 1 when it couldn't be put back or checked, after saying where it is.
restore_system_backup_without_copy() {
  local tool="$1" destination_path="$2" backup_path="$SYSTEM_BACKUP_DIR$2"
  if ! system_file_has_backup "$destination_path"; then
    if system_path_is_hidden "$backup_path"; then
      if [[ $DRY_RUN == true ]]; then
        log info "dry run, can't check for a backup at $backup_path: only root can look in its folder"
        return 0
      elif ! root_finds_nothing_at "$backup_path"; then
        log error "$tool: couldn't check for a backup at $backup_path"
        return 1
      fi
    fi
    log info "$tool: $destination_path isn't there; nothing to do"
    return 0
  fi
  # mv would replace a file that is there, or go inside a folder.
  if [[ $DRY_RUN != true ]] && ! root_finds_nothing_at "$destination_path"; then
    log error "$tool: couldn't check that nothing is at $destination_path; your file from before dotyard is still at $backup_path"
    return 1
  fi
  if ! run_cmd_as_root mv "$backup_path" "$destination_path"; then
    log error "$tool: couldn't put $destination_path back; your file from before dotyard is still at $backup_path"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: $destination_path was gone; put your file from before dotyard back"
  fi
  if is_systemd_file "$destination_path"; then
    run_cmd_as_root systemctl daemon-reload || true
  fi
}

# Removes a copy and puts back what was there before. A file that was changed
# since is left alone. An older version from the repo is only removed when there is a
# backup: that proves that dotyard put a file there.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
# Exit code: 1 when it stays and can be dotyard's, or when the old file couldn't be
# put back.
remove_system_file() {
  local tool="$1" source="$2" destination_path="$3" state unit
  local backup_path="$SYSTEM_BACKUP_DIR$3" has_backup=false old_file_is_back=true
  state="$(print_state_before_change "$source" "$destination_path")"
  case "$state" in
    missing)
      restore_system_backup_without_copy "$tool" "$destination_path"
      return
      ;;
    hidden)
      log info "dry run, can't check $destination_path: only root can look in its folder"
      return 0
      ;;
  esac
  # Looked up once, before anything is removed.
  if system_file_has_backup "$destination_path"; then
    has_backup=true
  elif [[ $DRY_RUN != true ]] && ! root_finds_nothing_at "$backup_path"; then
    log error "$tool: couldn't check for a backup at $backup_path; left $destination_path alone"
    return 1
  fi
  if [[ $state != copied ]]; then
    if [[ $state != differs || $has_backup != true ]] ||
      ! system_file_is_older_version "$source" "$destination_path"; then
      report_system_file_stays "$tool" "$source" "$destination_path" "$state" "$has_backup"
      return
    fi
  fi

  # Turn a unit off while its file is still there.
  unit="$(basename "$destination_path")"
  set_link_kind "$source" "$destination_path"
  if [[ $LINK_IS_SYSTEMD_UNIT == true ]] && is_systemd_file "$destination_path"; then
    run_cmd_as_root systemctl disable --now "$unit" || log warn "$tool: couldn't disable $unit"
  fi

  if ! run_cmd_as_root rm "$destination_path"; then
    log error "$tool: couldn't remove $destination_path"
    return 1
  fi
  if [[ $has_backup == true ]]; then
    if ! run_cmd_as_root mv "$backup_path" "$destination_path"; then
      log error "$tool: removed $destination_path, but couldn't put the old one back; it is still at $backup_path"
      old_file_is_back=false
    elif [[ $DRY_RUN != true ]]; then
      log success "$tool: removed $destination_path and put the old one back"
    fi
  elif [[ $DRY_RUN != true ]]; then
    log success "$tool: removed $destination_path"
  fi

  if is_systemd_file "$destination_path"; then
    run_cmd_as_root systemctl daemon-reload || true
  fi
  [[ $old_file_is_back == true ]]
}
