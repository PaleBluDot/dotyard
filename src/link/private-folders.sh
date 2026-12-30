# Keeps folders with private files readable only by the user.
#
# The 1Password CLI refuses to run when others can read its folder.

# The private folders, as paths in the home folder.
readonly PRIVATE_FOLDERS=(".config/op")

# Says whether a folder has to be private.
#   $1: the full path of the folder
is_private_folder() {
  local private_folder
  for private_folder in "${PRIVATE_FOLDERS[@]}"; do
    if [[ $1 == "$HOME/$private_folder" ]]; then
      return 0
    fi
  done
  return 1
}

# Prints the permissions of a file or folder as a number, such as 755.
#   $1: the path
print_file_permissions() {
  # Linux and macOS have different options for the same thing.
  stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"
}

# Takes away the access of others to a private folder that already exists. Does
# nothing for other folders.
#   $1: the tool, for messages
#   $2: the full path of the folder
restrict_private_folder() {
  local tool="$1" folder="$2"
  if is_private_folder "$folder" && [[ -d $folder && ! -L $folder && $(print_file_permissions "$folder") != 700 ]]; then
    run_cmd chmod 700 "$folder"
    if [[ $DRY_RUN != true ]]; then
      log success "$tool: set $(shorten_home_path "$folder") to 700 (owner-only)"
    fi
  fi
}

# Makes a folder with everything above it. A private folder is made private from
# the start.
#   $1: the full path of the folder
create_folder_for_link() {
  local folder="$1"
  if is_private_folder "$folder" && [[ ! -e $folder ]]; then
    run_cmd mkdir -p -m 700 "$folder"
  else
    run_cmd mkdir -p "$folder"
  fi
}
