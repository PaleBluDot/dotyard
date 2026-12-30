# Removes a tool's links and puts the backed-up files back.

# Removes the link to a config in the repo, and puts the backup back.
#   $1: the tool
#   $2: the destination, a path in the home folder
remove_symlink() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  local backup_path="$destination_path$BACKUP_SUFFIX"
  run_cmd rm "$destination_path"
  if [[ -e $backup_path || -L $backup_path ]]; then
    run_cmd mv "$backup_path" "$destination_path"
    if [[ $DRY_RUN != true ]]; then
      log success "$tool: unlinked $shown_destination and restored the backup"
    fi
  elif [[ $DRY_RUN != true ]]; then
    log success "$tool: unlinked $shown_destination"
  fi
}

# Removes what link made for one config: a link, a copy, or a file filled in
# from 1Password. Anything else is left alone.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
# Exit code: 1 when it is linked through a folder above it.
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
    injected | symlink)
      run_cmd rm "$destination_path"
      if [[ $DRY_RUN != true ]]; then
        log success "$tool: removed $shown_destination (dotyard link fills it in again)"
      fi
      ;;
    linked) remove_symlink "$tool" "$destination" ;;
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
