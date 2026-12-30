# Questions about file paths.
#
# What a path really points to, whether it is inside the dotfiles repo or a
# linked folder, and how to show it in messages (~ for the home folder).

# Absolute path with every symlink resolved. Missing paths come back as is.
_physical() {
  local path="$1" dir
  if [[ -d $path ]]; then
    (cd -P "$path" 2>/dev/null && pwd -P) || echo "$path"
  elif [[ -e $path ]]; then
    if dir="$(cd -P "$(dirname "$path")" 2>/dev/null && pwd -P)"; then
      echo "$dir/$(basename "$path")"
    else
      echo "$path"
    fi
  else
    echo "$path"
  fi
}

# Where a link's source lives: src is a path under config/.
_src_path() {
  echo "$DOTYARD_REPO/config/$1"
}

# The closest part of a path that exists: /a/b/c -> /a/b if c is missing.
_nearest_existing() {
  local path="$1"
  while [[ ! -e $path && ! -L $path && $path != "/" ]]; do
    path="$(dirname "$path")"
  done
  echo "$path"
}

# True when a path is inside the repo once symlinks are resolved.
_inside_repo() {
  local path repo
  path="$(_physical "$(_nearest_existing "$1")")"
  repo="$(_physical "$DOTYARD_REPO")"
  case "$path/" in
    "$repo/"*) return 0 ;;
    *) return 1 ;;
  esac
}

# The closest folder above a path that is a symlink, for messages.
_linked_parent() {
  local path
  path="$(dirname "$1")"
  while [[ $path != "/" && $path != "$HOME" ]]; do
    if [[ -L $path ]]; then
      echo "$path"
      return 0
    fi
    path="$(dirname "$path")"
  done
}

# ~/... form of a path under $HOME, for messages.
_tilde() {
  case "$1" in
    "$HOME"/*) echo "~/${1#"$HOME"/}" ;;
    *) echo "$1" ;;
  esac
}
