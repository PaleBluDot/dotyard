# Removes a tool's links and puts the backed-up files back.

# The files with the backup suffix that remove_link left alone, with commas between. For the
# end of wipe. Set by name_backup_that_stays.
BACKUPS_THAT_STAY=""

# Removes the link to a config in the repo, or a file filled in from 1Password,
# and puts the backup back.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when one of the two failed, after saying where the backup is.
remove_link_and_restore_backup() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  local backup_path="$destination_path$BACKUP_SUFFIX" has_backup=false backup_note=""
  if [[ -e $backup_path || -L $backup_path ]]; then
    has_backup=true
    backup_note="; your backup is still at $shown_destination$BACKUP_SUFFIX"
  fi
  if ! run_cmd rm "$destination_path"; then
    log error "$tool: couldn't remove $shown_destination$backup_note"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    if [[ $has_backup == true ]]; then
      run_cmd mv "$backup_path" "$destination_path"
    fi
    return 0
  fi
  if [[ $has_backup == false ]]; then
    log success "$tool: unlinked $shown_destination"
    return 0
  fi
  # When a link to a folder is there again, mv would put the backup in that folder:
  # in the dotfiles repo.
  if [[ -e $destination_path || -L $destination_path ]] || ! run_cmd mv "$backup_path" "$destination_path"; then
    log error "$tool: unlinked $shown_destination, but couldn't put the backup back$backup_note"
    return 1
  fi
  log success "$tool: unlinked $shown_destination and restored the backup"
}

# Names a file with the backup suffix that dotyard doesn't put back, because dotyard's own
# link isn't there. It can be a backup, but also a file that the user made. Does nothing
# without such a file.
#   $1: the tool
#   $2: the destination, a path in the home folder
name_backup_that_stays() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  local backup_path="$destination_path$BACKUP_SUFFIX" shown_backup="~/$2$BACKUP_SUFFIX"
  # Through a linked folder, it is a file of the dotfiles repo.
  if [[ ! -e $backup_path && ! -L $backup_path ]] || is_inside_dotfiles_repo "$(dirname "$destination_path")"; then
    return 0
  fi
  BACKUPS_THAT_STAY+="${BACKUPS_THAT_STAY:+, }$shown_backup"
  if [[ -e $destination_path || -L $destination_path ]]; then
    log warn "$tool: there is also a $shown_backup; keep the one you want"
  else
    # %q quotes a path with spaces, so that the command can be copied.
    log warn "$tool: $shown_destination isn't linked, but there is a $shown_backup. If you want it back: mv $(printf '%q %q' "$backup_path" "$destination_path")"
  fi
}

# Removes the link to a config that isn't in the repo any more, as after a git pull that
# archived the tool or deleted its folder. The link leads to nothing then. Anything that
# isn't clearly from dotyard is left alone.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination, a path in the home folder
# Exit code: 1 when it couldn't be removed.
remove_link_without_source() {
  local tool="$1" source="$2" destination="$3" destination_path="$HOME/$3"
  if file_is_filled_in_by_dotyard "$destination_path" ||
    { [[ -L $destination_path ]] && link_points_to "$destination_path" "$(config_source_path "$source")"; }; then
    remove_link_and_restore_backup "$tool" "$destination"
  else
    name_backup_that_stays "$tool" "$destination"
  fi
}

# Removes what link made for one config: a link, a copy, or a file filled in
# from 1Password. Anything else is left alone. The source can be gone from the repo.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
# Exit code: 1 when it couldn't be removed, or is linked through a folder above it.
remove_link() {
  local tool="$1" source="$2" destination="$3" destination_path shown_destination
  if [[ $destination == /* ]]; then
    remove_system_file "$tool" "$source" "$destination"
    return
  fi
  if [[ ! -e $(config_source_path "$source") ]]; then
    remove_link_without_source "$tool" "$source" "$destination"
    return
  fi
  destination_path="$HOME/$destination"
  shown_destination="~/$destination"
  set_link_state "$source" "$destination"
  log debug "$tool: $shown_destination is $LINK_STATE"

  case "$LINK_STATE" in
    linked | injected | symlink) remove_link_and_restore_backup "$tool" "$destination" ;;
    linked-parent)
      # Removing this would remove the file in the repo.
      log error "$tool: $shown_destination is linked through the folder $(shorten_home_path "$(nearest_linked_parent "$destination_path")"); unlink that folder instead"
      return 1
      ;;
    missing)
      log info "$tool: $shown_destination isn't linked; nothing to do"
      name_backup_that_stays "$tool" "$destination"
      ;;
    *)
      log warn "$tool: $shown_destination isn't a link to the repo ($(describe_link_state "$LINK_STATE" "$destination_path")); left it alone"
      name_backup_that_stays "$tool" "$destination"
      ;;
  esac
}

# Removes all links of a tool, also the ones whose config isn't in the repo any more.
#   $1: the tool
# Exit code: 1 when one of them failed. The others are still removed.
unlink_tool_configs() {
  local tool="$1" link_line position source destination all_removed=true
  local -a link_lines=()
  if ! tool_is_used_here "$tool"; then
    return 0
  fi
  while IFS= read -r link_line; do
    link_lines+=("$link_line")
  done < <(list_wanted_links "$tool")
  # The last one first, the reverse of linking. A systemd path unit is then
  # turned off before the service it starts is removed.
  for ((position = ${#link_lines[@]} - 1; position >= 0; position--)); do
    IFS=$'\t' read -r source destination <<<"${link_lines[position]}"
    remove_link "$tool" "$source" "$destination" || all_removed=false
  done
  [[ $all_removed == true ]]
}
