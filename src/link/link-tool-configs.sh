# Puts all configs of one tool in place, and clones the repos it needs.

# Puts one config from manifest.yml in place: as a link, as a copy owned by
# root, or filled in from 1Password.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
# Exit code: 1 when it isn't in place afterwards.
create_link() {
  local tool="$1" source="$2" destination="$3"
  if [[ -z $source || -z $destination ]]; then
    log error "$tool: a link in manifest.yml is missing its source or dest"
    return 1
  fi
  set_link_kind "$source" "$destination"
  if [[ $LINK_IS_COPY == true ]]; then
    install_system_file "$tool" "$source" "$destination"
  elif [[ $LINK_HAS_SECRETS == true ]]; then
    create_file_with_secrets "$tool" "$(config_source_path "$source")" "$destination"
  else
    create_symlink "$tool" "$(config_source_path "$source")" "$destination"
  fi
}

# Puts all configs of a tool in place and clones its repos.
#   $1: the tool
# Exit code: 1 when something isn't in place afterwards.
link_tool_configs() {
  local tool="$1" source destination repo all_in_place=true
  replace_folder_links "$tool"
  # One that fails doesn't stop the others.
  while IFS=$'\t' read -r source destination; do
    create_link "$tool" "$source" "$destination" || all_in_place=false
  done < <(list_tool_links "$tool")

  # Clones often go inside a folder that a link has to make first.
  if [[ $all_in_place != true ]]; then
    return 1
  fi
  while IFS=$'\t' read -r repo destination; do
    clone_repo "$tool" "$repo" "$destination" || all_in_place=false
  done < <(list_tool_clones "$tool")
  [[ $all_in_place == true ]]
}
