# The note at the end of dotyard status: folders in ~/.config that dotyard
# doesn't manage, so that the user can add them. This only reads.

# How many names the note shows without --verbose.
readonly UNMANAGED_FOLDERS_SHOWN=10

# Prints the names of the folders in ~/.config that a tool's links go to, one
# per line. A folder can have another name than its tool.
list_config_folders_of_tools() {
  local tool destination folder_name
  while IFS= read -r tool; do
    while IFS=$'\t' read -r _ destination; do
      if [[ $destination == .config/* ]]; then
        folder_name="${destination#.config/}"
        # Only the first folder: Code for Code/User/settings.json.
        echo "${folder_name%%/*}"
      fi
    done < <(list_tool_links "$tool")
  done < <(list_manifest_tools)
}

# Says whether a folder has nothing to keep in a dotfiles repo: it is empty,
# or has only folders with the name of a cache, state or logs.
#   $1: the full path of the folder
folder_only_holds_caches() {
  local entry_path
  # The second pattern is for hidden files.
  for entry_path in "$1"/* "$1"/.[!.]*; do
    # A pattern that fits nothing stays as it is, and doesn't exist.
    if [[ ! -e $entry_path && ! -L $entry_path ]]; then
      continue
    fi
    if [[ ! -d $entry_path ]]; then
      return 1
    fi
    case "${entry_path##*/}" in
      *[Cc]ache | [Cc]aches | [Ss]tate | [Ll]og | [Ll]ogs) ;;
      *) return 1 ;;
    esac
  done
}

# Prints the names of the folders in ~/.config that dotyard doesn't manage and
# that dotyard add can take, one per line.
list_unmanaged_config_folders() {
  local folder_path folder_name folders_of_tools
  folders_of_tools="$(list_config_folders_of_tools)"
  for folder_path in "$HOME/.config"/*; do
    folder_name="${folder_path##*/}"
    if [[ ! -d $folder_path || $folder_name == dotyard ]]; then
      continue
    fi
    if [[ -L $folder_path ]] && is_inside_dotfiles_repo "$folder_path"; then
      continue
    fi
    # A backup that dotyard made, or the config of a tool that was put away.
    if [[ $folder_name == *"$BACKUP_SUFFIX" ]] || tool_is_archived "$folder_name"; then
      continue
    fi
    # The repo has it already, or add refuses its name, such as one with a space
    # or theme, a folder that isn't a tool.
    if tool_exists "$folder_name" || is_line_in_list "$folder_name" "$folders_of_tools" ||
      [[ -e $DOTYARD_REPO/config/$folder_name ]] || ! name_can_be_a_tool "$folder_name"; then
      continue
    fi
    if ! folder_only_holds_caches "$folder_path"; then
      echo "$folder_name"
    fi
  done
}

# Shows how many folders dotyard doesn't manage, and the first names. All names
# with --verbose. Shows nothing when there are none.
show_unmanaged_config_folders() {
  local folder_name shown_names="" folder_count=0
  while IFS= read -r folder_name; do
    folder_count=$((folder_count + 1))
    if [[ $VERBOSE == true || $folder_count -le $UNMANAGED_FOLDERS_SHOWN ]]; then
      shown_names="${shown_names:+$shown_names, }$folder_name"
    fi
  done < <(list_unmanaged_config_folders)
  if [[ $folder_count -eq 0 ]]; then
    return 0
  fi
  if [[ $VERBOSE != true && $folder_count -gt $UNMANAGED_FOLDERS_SHOWN ]]; then
    shown_names+=", ... (all: dotyard status --verbose)"
  fi
  print_result ""
  print_result "Folders in ~/.config that dotyard doesn't manage: $folder_count"
  print_result "  $shown_names"
  print_result "  dotyard add <name> takes one into your dotfiles repo"
}
