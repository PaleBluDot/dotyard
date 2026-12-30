# Copies config files to places outside the home folder, such as /etc.
#
# These are copies owned by root instead of links. A file that was in the way
# is backed up and put back by unlink. A copied systemd unit is turned on.

# Where a system file that was in the way is kept. Not next to the file itself:
# in a folder with hooks, the system would run the backup too.
SYSTEM_BACKUP_DIR="/var/lib/dotyard/backup"

# Puts a copy of a config in its place outside the home folder.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
# Exit code: 1 when the copy isn't in place afterwards.
install_system_file() {
  local tool="$1" source="$2" destination_path="$3" source_path state
  source_path="$(config_source_path "$source")"
  if [[ ! -f $source_path ]]; then
    log error "$tool: source config/$source doesn't exist"
    return 1
  fi
  state="$(print_system_file_state "$source_path" "$destination_path")"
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
    differs)
      ask_to_replace_system_file "$tool" "$destination_path" || return 1
      back_up_system_file "$tool" "$destination_path" || return 1
      ;;
  esac
  copy_system_file "$tool" "$source" "$destination_path"
}

# Asks whether a system file that differs from the repo may be replaced. Doesn't
# ask with --force or in a dry run.
#   $1: the tool
#   $2: the full path of the file
# Exit code: 1 when it may not.
ask_to_replace_system_file() {
  local tool="$1" destination_path="$2" backup_note
  if [[ $FORCE == true ]]; then
    return 0
  fi
  # back_up_system_file never replaces an older backup, so say what is lost.
  backup_note="the old one is kept in $SYSTEM_BACKUP_DIR"
  if system_file_has_backup "$destination_path"; then
    backup_note="without a backup: $SYSTEM_BACKUP_DIR keeps the file from before dotyard"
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

# Says whether the backup folder has a file for this path. A link to nothing
# counts too.
#   $1: the full path of the system file
system_file_has_backup() {
  [[ -e $SYSTEM_BACKUP_DIR$1 || -L $SYSTEM_BACKUP_DIR$1 ]]
}

# Copies a system file to the backup folder. An older backup stays: that is the
# file from before dotyard.
#   $1: the tool
#   $2: the full path of the file
# Exit code: 1 when there is no backup afterwards. The file must then stay.
back_up_system_file() {
  local tool="$1" destination_path="$2" backup_path="$SYSTEM_BACKUP_DIR$2"
  if system_file_has_backup "$destination_path"; then
    return 0
  fi
  if ! run_cmd_as_root mkdir -p "$(dirname "$backup_path")"; then
    log error "$tool: couldn't make the backup folder for $destination_path; left the file alone"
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
}

# Writes the copy, owned by root, and turns it on when it is a systemd unit.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
# Exit code: 1 when it failed.
copy_system_file() {
  local tool="$1" source="$2" destination_path="$3"
  local source_path permissions=644 filled_file
  source_path="$(config_source_path "$source")"
  if [[ -x $source_path ]]; then
    permissions=755
  fi
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy config/$source to $destination_path (root-owned, $permissions)"
    reload_and_enable_systemd_unit "$tool" "$source" "$destination_path"
    return 0
  fi

  filled_file="$(mktemp)"
  print_filled_system_file "$source_path" >"$filled_file"
  run_cmd_as_root mkdir -p "$(dirname "$destination_path")"
  # Take a link away first, or the copy would be written to what it points to.
  if [[ -L $destination_path ]]; then
    run_cmd_as_root rm -f "$destination_path"
  fi
  # 0 is root's number. Its group has another name on macOS.
  if ! run_cmd_as_root install -o 0 -g 0 -m "$permissions" "$filled_file" "$destination_path"; then
    rm -f "$filled_file"
    log error "$tool: copying $destination_path failed"
    return 1
  fi
  rm -f "$filled_file"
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

# Removes a copy and puts back what was there before. A file that was changed
# since is left alone.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the full path of the copy
# Exit code: 1 when it couldn't be removed or the old file couldn't be put back.
remove_system_file() {
  local tool="$1" source="$2" destination_path="$3" state unit
  local backup_path="$SYSTEM_BACKUP_DIR$3" old_file_is_back=true
  state="$(print_system_file_state "$(config_source_path "$source")" "$destination_path")"
  if [[ $state == missing ]]; then
    log info "$tool: $destination_path isn't there; nothing to do"
    return 0
  fi
  if [[ $state != copied ]]; then
    log warn "$tool: $destination_path differs from the repo ($(describe_link_state "$state")); left it alone"
    return 0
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
  if system_file_has_backup "$destination_path"; then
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
