# Says whether links and copies are in place.
#
# The answer is a word such as linked or missing, and there is a readable text
# for each word. Nothing is changed here.
#
# The words for a link:
#   linked          it points to the config in the repo
#   linked-parent   a folder above it is a link, so it is the repo's file already
#   elsewhere       a link to something else
#   broken          a link to something that doesn't exist
#   file, folder    a real file or folder is in the way
#   missing         there is nothing
# For a system file, which is a copy:
#   copied          a file with the same content as in the repo
#   differs         something else is there: a changed file, or a link
#   folder          a folder is in the way
#   missing         there is nothing
#   hidden          only root can look in its folder, so it can't be checked
# For a file filled in from a password manager:
#   injected        the file is there, and dotyard filled it in
#   file            a file that dotyard didn't fill in is in the way
#   symlink         an old link to the config in the repo is still in its place
#   elsewhere       a link of the user's own, to something else
#   broken          a link of the user's own, to something that doesn't exist
#   folder          something else is in the way
#   missing         there is nothing

# The state of one link. Set by set_link_state.
LINK_STATE=""

# Prints the state of a link.
#   $1: the full path of the config in the repo
#   $2: the full path of the link
print_link_state() {
  local source_path="$1" destination_path="$2"
  if [[ -L $destination_path ]]; then
    if [[ ! -e $destination_path ]]; then
      echo "broken"
    elif link_points_to "$destination_path" "$source_path"; then
      echo "linked"
    else
      echo "elsewhere"
    fi
  elif [[ -e $destination_path ]]; then
    if [[ $(resolve_symlinks "$destination_path") == "$(resolve_symlinks "$source_path")" ]]; then
      echo "linked-parent"
    elif [[ -d $destination_path ]]; then
      echo "folder"
    else
      echo "file"
    fi
  else
    echo "missing"
  fi
}

# Says whether a link leads to a path, directly or through other links.
#   $1: the link
#   $2: the path
link_points_to() {
  local link_path="$1" expected_path="$2" link_target
  link_target="$(readlink "$link_path")"
  # A relative link starts from the folder the link is in.
  if [[ $link_target != /* ]]; then
    link_target="$(dirname "$link_path")/$link_target"
  fi
  # Nearly always the link has the path itself. Following all links takes
  # longer, so do that only when it is needed.
  [[ ${link_target%/} == "${expected_path%/}" ]] ||
    [[ $(resolve_symlinks "$link_target") == "$(resolve_symlinks "$expected_path")" ]]
}

# Puts the state of a tool's link in LINK_STATE, whatever kind of
# link it is.
#   $1: the source, a path in config/
#   $2: the destination
set_link_state() {
  local source="$1" destination="$2" source_path destination_path
  # The same as config_source_path and full_destination_path. This runs for
  # every link of every tool, so it doesn't start processes for them.
  source_path="$DOTYARD_REPO/config/$source"
  destination_path="$destination"
  if [[ $destination != /* ]]; then
    destination_path="$HOME/$destination"
  fi

  set_link_kind "$source" "$destination"
  if [[ $LINK_IS_COPY == true ]]; then
    LINK_STATE="$(print_system_file_state "$source_path" "$destination_path")"
  elif [[ $LINK_HAS_SECRETS != true ]]; then
    LINK_STATE="$(print_link_state "$source_path" "$destination_path")"
  elif [[ -L $destination_path ]] && link_points_to "$destination_path" "$source_path"; then
    LINK_STATE="symlink"
  elif [[ -L $destination_path ]]; then
    # The user's own link: elsewhere or broken.
    LINK_STATE="$(print_link_state "$source_path" "$destination_path")"
  elif file_is_filled_in_by_dotyard "$destination_path"; then
    LINK_STATE="injected"
  elif [[ -f $destination_path ]]; then
    LINK_STATE="file"
  elif [[ -e $destination_path ]]; then
    LINK_STATE="folder"
  else
    LINK_STATE="missing"
  fi
}

# Says whether a state means that everything is as it should be.
#   $1: the state
link_state_is_good() {
  case "$1" in
    linked | linked-parent | injected | copied) return 0 ;;
    *) return 1 ;;
  esac
}

# Prints a system file as it has to be installed: $HOME and $USER in it are
# replaced by the user's own. The file in the repo doesn't name the user. The
# installed one has to, because root uses it, and root's $HOME is another one.
#   $1: the full path of the file in the repo, or /dev/stdin
print_filled_system_file() {
  sed -e "s|\$HOME|$HOME|g" -e "s|\$USER|$(id -un)|g" "$1"
}

# Prints the SHA-256 of what it reads from stdin.
calculate_sha256() {
  # Linux has sha256sum, macOS has shasum.
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

# Says whether the user can't see if something is at a path, because only root can
# look in a folder above it. For Bash such a file doesn't exist.
#   $1: the full path
system_path_is_hidden() {
  local existing_path
  if [[ $EUID -eq 0 || -e $1 || -L $1 ]]; then
    return 1
  fi
  existing_path="$(nearest_existing_path "$1")"
  # A link that leads into such a folder looks the same as a link to nothing.
  [[ ! -x $existing_path && (-d $existing_path || -L $existing_path) ]]
}

# Prints the SHA-256 of an installed system file.
#   $1: the full path
#   $2: true to read it as root
# Exit code: not 0 when it can't be read.
print_system_file_checksum() {
  run_with_sudo_if "$2" cat "$1" 2>/dev/null | calculate_sha256
}

# Prints the state of a system file.
#   $1: the full path of the file in the repo
#   $2: the full path of the installed file
#   $3: true to look as root, which can ask for the sudo password. Never in a dry
#       run. Without it, the state can be hidden.
print_system_file_state() {
  local source_path="$1" destination_path="$2" look_as_root="${3:-false}" installed_checksum
  if [[ $look_as_root != true ]] && system_path_is_hidden "$destination_path"; then
    echo "hidden"
  elif run_with_sudo_if "$look_as_root" test -L "$destination_path"; then
    # Also when it leads to the right content: root must not follow a link to a
    # file that the user can change.
    echo "differs"
  elif run_with_sudo_if "$look_as_root" test -d "$destination_path"; then
    echo "folder"
  # Not "if it doesn't exist": when sudo itself fails, the file must not count as
  # missing.
  elif run_with_sudo_if "$look_as_root" test ! -e "$destination_path"; then
    echo "missing"
  # Compared by checksum, because small systems don't have cmp.
  elif installed_checksum="$(print_system_file_checksum "$destination_path" "$look_as_root")" &&
    # The source can be gone from the repo, for an archived tool. Then nothing is the same.
    [[ $(print_filled_system_file "$source_path" 2>/dev/null | calculate_sha256) == "$installed_checksum" ]]; then
    echo "copied"
  else
    echo "differs"
  fi
}

# Prints a state as a readable text.
#   $1: the state
#   $2: the full path of the link. Only needed for elsewhere and broken.
describe_link_state() {
  case "$1" in
    copied) echo "copied (root-owned)" ;;
    differs) echo "differs from the repo; dotyard link copies it again" ;;
    hidden) echo "can't be checked: only root can look in its folder" ;;
    injected) echo "filled in from your password manager" ;;
    symlink) echo "still a symlink; dotyard link fills it in from your password manager" ;;
    linked) echo "linked" ;;
    linked-parent) echo "linked (through a linked parent folder)" ;;
    elsewhere) echo "links somewhere else: $(readlink "$2")" ;;
    broken) echo "broken link to $(readlink "$2")" ;;
    file) echo "a real file is in the way" ;;
    folder) echo "a real folder is in the way" ;;
    missing) echo "not linked" ;;
  esac
}
