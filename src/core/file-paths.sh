# Questions about file paths.
#
# What a path really points to, whether it is inside the dotfiles repo or a
# linked folder, and how to show it in messages (~ for the home folder).

# Says whether a path is the home folder or ~/.config itself, also through a link
# to a folder above it. Those are never deleted, not even with --force. A path that
# is a link itself doesn't count: removing it only removes the link.
#   $1: the full path
is_home_or_config_folder() {
  # -ef: both are the same folder on the disk.
  [[ ! -L $1 && ($1 -ef $HOME || $1 -ef $HOME/.config) ]]
}

# Prints the full path with every link in it followed. A path that doesn't exist
# comes back as it is. When the path itself is a link to a file, only the
# folders above it are followed.
#   $1: the path
resolve_symlinks() {
  local path="$1" real_folder
  if [[ -d $path ]]; then
    (cd -P "$path" 2>/dev/null && pwd -P) || echo "$path"
  elif [[ -e $path ]]; then
    if real_folder="$(cd -P "$(dirname "$path")" 2>/dev/null && pwd -P)"; then
      echo "$real_folder/$(basename "$path")"
    else
      echo "$path"
    fi
  else
    echo "$path"
  fi
}

# Prints the full path of a config in the dotfiles repo.
#   $1: its path in config/, such as git/ignore
config_source_path() {
  echo "$DOTYARD_REPO/config/$1"
}

# Prints the closest part of a path that exists: /a/b for /a/b/c when c is
# missing.
#   $1: the path
nearest_existing_path() {
  local path="$1"
  # -e is false for a link to nothing, so -L asks for that too.
  while [[ ! -e $path && ! -L $path && $path != "/" ]]; do
    path="$(dirname "$path")"
  done
  echo "$path"
}

# Says whether a path is inside the dotfiles repo once all links are followed.
#   $1: the path. It doesn't have to exist.
is_inside_dotfiles_repo() {
  local real_path real_repo
  real_path="$(resolve_symlinks "$(nearest_existing_path "$1")")"
  real_repo="$(resolve_symlinks "$DOTYARD_REPO")"
  # The slashes keep a folder such as dotfiles-old from matching dotfiles.
  case "$real_path/" in
    "$real_repo/"*) return 0 ;;
    *) return 1 ;;
  esac
}

# Checks that a folder isn't the dotfiles repo and doesn't have it inside, once all
# links are followed. Deleting or moving such a folder would take the repo along.
#   $1: the tool, for the message
#   $2: the full path of the folder
# Exit code: 1 when the repo is there, after saying so.
check_folder_is_without_dotfiles_repo() {
  # The slashes keep a folder such as dotfiles-old from matching dotfiles.
  case "$(resolve_symlinks "$DOTYARD_REPO")/" in
    "$(resolve_symlinks "$2")/"*)
      log error "$1: your dotfiles repo is in $(shorten_home_path "$2"), so that folder has to stay; move the repo to another place first"
      return 1
      ;;
  esac
}

# Prints the closest folder above a path that is a link, for messages. Nothing
# when there is none below the home folder.
#   $1: the path
nearest_linked_parent() {
  local folder
  folder="$(dirname "$1")"
  while [[ $folder != "/" && $folder != "$HOME" ]]; do
    if [[ -L $folder ]]; then
      echo "$folder"
      return 0
    fi
    folder="$(dirname "$folder")"
  done
}

# Makes the path of a folder full, and sets FULL_PATH to it. A ~ at the start
# becomes the home folder.
#   $1: the path. It doesn't have to exist.
set_full_folder_path() {
  expand_home_folder "$1"
  if [[ $FULL_PATH != /* ]]; then
    FULL_PATH="$PWD/$FULL_PATH"
  fi
  # -x: cd fails in a folder that the user may not open.
  if [[ -d $FULL_PATH && -x $FULL_PATH ]]; then
    # Takes out parts such as . and .. and a / at the end.
    FULL_PATH="$(cd "$FULL_PATH" && pwd)"
  else
    FULL_PATH="${FULL_PATH%/}"
  fi
}

# Prints a path for messages: ~/... when it is in the home folder.
#   $1: the path
shorten_home_path() {
  case "$1" in
    "$HOME"/*) echo "~/${1#"$HOME"/}" ;;
    *) echo "$1" ;;
  esac
}
