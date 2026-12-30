# Removes a tool's links and puts the backed-up files back.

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

# Removes what link made for one config: a link, a copy, or a file filled in
# from 1Password. Anything else is left alone.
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
    missing) log info "$tool: $shown_destination isn't linked; nothing to do" ;;
    *) log warn "$tool: $shown_destination isn't a link to the repo ($(describe_link_state "$LINK_STATE" "$destination_path")); left it alone" ;;
  esac
}

# Removes all links of a tool.
#   $1: the tool
# Exit code: 1 when one of them failed. The others are still removed.
unlink_tool_configs() {
  local tool="$1" link_line position source destination all_removed=true
  local -a link_lines=()
  while IFS= read -r link_line; do
    link_lines+=("$link_line")
  done < <(list_tool_links "$tool")
  # The last one first, the reverse of linking. A systemd path unit is then
  # turned off before the service it starts is removed.
  for ((position = ${#link_lines[@]} - 1; position >= 0; position--)); do
    IFS=$'\t' read -r source destination <<<"${link_lines[position]}"
    remove_link "$tool" "$source" "$destination" || all_removed=false
  done
  [[ $all_removed == true ]]
}

# Removes the links that an archived tool still has, as after a git pull without
# dotyard. Its config isn't in config/ any more, so unlink_tool_configs finds none.
#   $1: the tool
# Exit code: 1 when one of them couldn't be removed.
unlink_archived_tool_configs() {
  local tool="$1" source destination destination_path all_removed=true
  # load_manifest leaves archived tools out, so this wasn't read yet.
  load_shipped_manifest "$tool" || return 1
  while IFS=$'\t' read -r source destination; do
    destination_path="$(full_destination_path "$destination")"
    if [[ $destination == /* ]]; then
      # Without the config, nothing shows that the file is dotyard's copy.
      if [[ -e $destination_path ]]; then
        log warn "$tool: $destination_path isn't a link; left it alone"
      fi
    elif file_is_filled_in_by_dotyard "$destination_path" ||
      { [[ -L $destination_path ]] && link_points_to "$destination_path" "$(config_source_path "$source")"; }; then
      remove_link_and_restore_backup "$tool" "$destination" || all_removed=false
    fi
  done < <(list_wanted_links "$tool")
  remove_old_folder_links "$tool" || all_removed=false
  [[ $all_removed == true ]]
}
