# Says whether links and copies are in place.
#
# The answer is a word such as linked or missing, for one link or for a whole
# tool, and there is a readable text for each. Nothing is changed here.

# State of one link:
#   linked          dest is a symlink to src
#   linked-parent   dest is src already, through a linked parent folder
#   elsewhere       dest is a symlink to somewhere else
#   broken          dest is a symlink to nothing
#   file / folder   a real file or folder is in the way
#   missing         nothing at dest
print_link_state() {
  local src_path="$1" dest_path="$2" target
  if [[ -L $dest_path ]]; then
    if [[ ! -e $dest_path ]]; then
      echo "broken"
      return 0
    fi
    target="$(readlink "$dest_path")"
    case "$target" in
      /*) ;;
      *) target="$(dirname "$dest_path")/$target" ;;
    esac
    # Most links point straight at the repo path: no need to resolve both.
    if [[ ${target%/} == "${src_path%/}" ]] ||
      [[ $(resolve_symlinks "$target") == "$(resolve_symlinks "$src_path")" ]]; then
      echo "linked"
    else
      echo "elsewhere"
    fi
  elif [[ -e $dest_path ]]; then
    if [[ $(resolve_symlinks "$dest_path") == "$(resolve_symlinks "$src_path")" ]]; then
      echo "linked-parent"
    elif [[ -d $dest_path ]]; then
      echo "folder"
    else
      echo "file"
    fi
  else
    echo "missing"
  fi
}

# State of one manifest.yml link. An inject link is a filled-in file, not
# a symlink: "injected" when it's there, "symlink" when an old link is
# still in its place.
_tool_link_state() {
  set_link_state "$@"
  echo "$LINK_STATE"
}

# _tool_link_state into LINK_STATE.
LINK_STATE=""
set_link_state() {
  local tool="$1" src="$2" dest_path src_path="$DOTYARD_REPO/config/$2"
  case "$3" in
    /*) dest_path="$3" ;;
    *) dest_path="$HOME/$3" ;;
  esac
  set_link_kind "$src" "$3"
  if [[ $LINK_IS_COPY == true ]]; then
    LINK_STATE="$(print_system_file_state "$src_path" "$dest_path")"
  elif [[ $LINK_HAS_SECRETS != true ]]; then
    LINK_STATE="$(print_link_state "$src_path" "$dest_path")"
  elif [[ -L $dest_path ]]; then
    LINK_STATE="symlink"
  elif [[ -f $dest_path ]]; then
    LINK_STATE="injected"
  elif [[ -e $dest_path ]]; then
    LINK_STATE="folder"
  else
    LINK_STATE="missing"
  fi
}

# The repo's version of a system file with the literal text $HOME and
# $USER filled in for this user. The repo holds no home path or user name;
# the installed copy needs the real ones (it runs as root, where $HOME is
# /root, and systemd unit lines don't expand variables).
print_filled_system_file() {
  sed -e "s|\$HOME|$HOME|g" -e "s|\$USER|$(id -un)|g" "$1"
}

# State of a system file (a dest outside $HOME):
#   copied   dest is a regular file with the repo's content
#   differs  something else is there (changed by hand, or a symlink)
#   folder   a folder is in the way
#   missing  nothing at dest
# SHA-256 of stdin, hex only. sha256sum (Linux) or shasum (macOS).
calculate_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

print_system_file_state() {
  local src_path="$1" dest_path="$2"
  if [[ -d $dest_path && ! -L $dest_path ]]; then
    echo "folder"
  elif [[ -f $dest_path && ! -L $dest_path ]] &&
    # sha256sum (coreutils) rather than cmp: minimal systems lack diffutils
    [[ $(print_filled_system_file "$src_path" | sha256sum) == "$(sha256sum <"$dest_path")" ]]; then
    echo "copied"
  elif [[ -e $dest_path || -L $dest_path ]]; then
    echo "differs"
  else
    echo "missing"
  fi
}

# A link state in words.
describe_link_state() {
  case "$1" in
    copied)        echo "copied (root-owned)" ;;
    differs)       echo "differs from the repo; dotyard link copies it again" ;;
    injected)      echo "filled in from 1Password" ;;
    symlink)       echo "still a symlink; dotyard link fills it in from 1Password" ;;
    linked)        echo "linked" ;;
    linked-parent) echo "linked (through a linked parent folder)" ;;
    elsewhere)     echo "links somewhere else: $(readlink "$2")" ;;
    broken)        echo "broken link to $(readlink "$2")" ;;
    file)          echo "a real file is in the way" ;;
    folder)        echo "a real folder is in the way" ;;
    missing)       echo "not linked" ;;
  esac
}
