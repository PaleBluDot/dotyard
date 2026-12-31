# Replaces an old link to a whole config folder with a real folder.
#
# Needed when a tool used to link its whole folder (~/.config/zsh to config/zsh)
# and now links only the files in it. Otherwise the new links would end up
# inside the dotfiles repo.

# The folders whose link was replaced, or would be in a dry run. One per line.
REPLACED_FOLDER_LINKS=""

# Reads links from stdin, as list_tool_links prints them, and prints the folders in
# the home folder that they go in, one per line and each one once.
list_folders_with_links() {
  local source destination folder listed_folders=""
  while IFS=$'\t' read -r source destination; do
    # A full path is a system file.
    if [[ -z $destination || $destination == /* ]]; then
      continue
    fi
    folder="$(dirname "$HOME/$destination")"
    if ! is_line_in_list "$folder" "$listed_folders"; then
      listed_folders+="$folder"$'\n'
      echo "$folder"
    fi
  done
}

# Says whether a folder is a link to the config folder of a tool. Also when that
# folder is gone, as after a git pull that archived the tool.
#   $1: the tool
#   $2: the full path of the folder
folder_is_link_to_tool_config() {
  [[ -L $2 ]] && link_points_to "$2" "$DOTYARD_REPO/config/$1"
}

# Prints the clones of a tool that were made through a link to its folder, so
# that they are really in the repo. One per line: where it is in the repo, a
# tab, and where it has to go. Only clones that git ignores: what the repo
# tracks is never moved.
#   $1: the tool
#   $2: the full path of the link to the folder
list_clones_in_repo() {
  local tool="$1" linked_folder="$2" real_folder repo destination new_path old_path listed_clones="" listed_clone
  local is_inside_other_clone
  real_folder="$(resolve_symlinks "$linked_folder")"
  while IFS=$'\t' read -r repo destination; do
    new_path="$HOME/$destination"
    [[ $new_path == "$linked_folder"/* ]] || continue
    old_path="$real_folder/${new_path#"$linked_folder"/}"
    [[ -d $old_path/.git ]] || continue

    # A clone inside another one, such as a plugin, moves along with that one.
    is_inside_other_clone=false
    while IFS= read -r listed_clone; do
      if [[ -n $listed_clone && $old_path == "$listed_clone"/* ]]; then
        is_inside_other_clone=true
      fi
    done <<<"$listed_clones"

    if [[ $is_inside_other_clone == false ]] && git_ignores_path "$old_path"; then
      listed_clones+="$old_path"$'\n'
      printf '%s\t%s\n' "$old_path" "$new_path"
    fi
  done < <(list_tool_clones "$tool")
}

# Replaces the link to a folder with a real, empty folder, and moves the clones
# out of the repo into it.
#   $1: the tool
#   $2: the full path of the link
# Exit code: 1 when a step failed. A clone that couldn't be moved is still in the
# repo.
replace_folder_link() {
  local tool="$1" folder="$2" clones_to_move old_path new_path all_moved=true
  # Look for the clones first: they can only be found while the link is there.
  clones_to_move="$(list_clones_in_repo "$tool" "$folder")"
  if ! run_cmd rm "$folder" || ! run_cmd mkdir -p "$folder"; then
    log error "$tool: couldn't make $(shorten_home_path "$folder") a real folder instead of a link"
    return 1
  fi
  REPLACED_FOLDER_LINKS+="$folder"$'\n'
  if [[ $DRY_RUN != true ]]; then
    log info "$tool: $(shorten_home_path "$folder") linked the whole folder; it's a real folder now, with links and copies inside"
  fi
  while IFS=$'\t' read -r old_path new_path; do
    [[ -n $old_path ]] || continue
    if ! run_cmd mkdir -p "$(dirname "$new_path")" || ! run_cmd mv "$old_path" "$new_path"; then
      log error "$tool: couldn't move the clone $old_path to $(shorten_home_path "$new_path")"
      all_moved=false
    elif [[ $DRY_RUN != true ]]; then
      log info "$tool: moved the clone ${old_path#"$(resolve_symlinks "$DOTYARD_REPO")"/} out of the repo to $(shorten_home_path "$new_path")"
    fi
  done <<<"$clones_to_move"
  [[ $all_moved == true ]]
}

# Replaces all links to a whole folder that are in the way of a tool's links.
#   $1: the tool
# Exit code: 1 when one of them failed. The others are still replaced.
replace_folder_links() {
  local tool="$1" folder all_replaced=true
  while IFS= read -r folder; do
    # In a dry run the link is still there, so look at the list too.
    if ! is_line_in_list "$folder" "$REPLACED_FOLDER_LINKS" && folder_is_link_to_tool_config "$tool" "$folder"; then
      replace_folder_link "$tool" "$folder" || all_replaced=false
    fi
  done < <(list_tool_links "$tool" | list_folders_with_links)
  [[ $all_replaced == true ]]
}

# Says whether this is a dry run and a path is in a folder whose link would have
# been replaced. The link is still there then, so the path looks as if it is in
# the repo.
#   $1: the full path
is_under_replaced_folder_link() {
  local folder
  if [[ $DRY_RUN != true ]]; then
    return 1
  fi
  while IFS= read -r folder; do
    if [[ -n $folder && $1 == "$folder"/* ]]; then
      return 0
    fi
  done <<<"$REPLACED_FOLDER_LINKS"
  return 1
}

# For unlink, wipe and archive: removes old links to a whole folder. The tool
# doesn't have them any more, so unlink_tool_configs doesn't know them.
#   $1: the tool
# Exit code: 1 when one of them couldn't be removed.
remove_old_folder_links() {
  local tool="$1" folder all_removed=true
  while IFS= read -r folder; do
    if folder_is_link_to_tool_config "$tool" "$folder"; then
      if ! run_cmd rm "$folder"; then
        log error "$tool: couldn't remove the old folder link $(shorten_home_path "$folder")"
        all_removed=false
      elif [[ $DRY_RUN != true ]]; then
        log success "$tool: unlinked the old folder link $(shorten_home_path "$folder")"
      fi
    fi
    # Not list_tool_links: that leaves out every link of an archived tool.
  done < <(list_wanted_links "$tool" | list_folders_with_links)
  [[ $all_removed == true ]]
}
