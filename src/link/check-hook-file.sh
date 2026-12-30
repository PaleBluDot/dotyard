# Decides whether a hook may run. A hook does anything the user can do, so
# dotyard only runs one that is the user's own and that nobody else can change.

# Why a hook can't run. Set by check_hook_can_run.
HOOK_PROBLEM=""

# The file that a hook really is, after following a link. Set by
# set_real_hook_path. This path is checked and then run, so that nobody can
# point the link at another file in between.
REAL_HOOK_PATH=""

# Puts in HOOK_PROBLEM why a hook must not or can't run. Empty when it is fine.
# Also sets REAL_HOOK_PATH, the path to run.
#   $1: the path of the hook
check_hook_can_run() {
  local hook_path="$1" first_characters=""
  HOOK_PROBLEM=""
  set_real_hook_path "$hook_path"
  if [[ -z $HOOK_PROBLEM ]]; then
    set_write_access_problem "$REAL_HOOK_PATH"
  fi
  if [[ -n $HOOK_PROBLEM ]]; then
    return 0
  fi
  if [[ ! -r $REAL_HOOK_PATH ]]; then
    HOOK_PROBLEM="it can't be read"
    return 0
  fi
  # dotyard starts Bash for a .sh file. Any other file has to start by itself.
  if [[ $hook_path == *.sh ]]; then
    return 0
  fi
  IFS= read -r -n 2 first_characters <"$REAL_HOOK_PATH" || true
  if [[ $first_characters != '#!' ]]; then
    HOOK_PROBLEM="it has no #! line, so it isn't clear which program runs it"
  elif [[ ! -x $REAL_HOOK_PATH ]]; then
    HOOK_PROBLEM="it has no permission to run; fix it with: chmod +x $(shorten_home_path "$hook_path")"
  fi
}

# Puts the file that a hook really is in REAL_HOOK_PATH, or in HOOK_PROBLEM why
# that can't be found out. A hook can be a link to a file, but not to another
# link: the folder of that one would need checks too.
#   $1: the path of the hook
set_real_hook_path() {
  local file_path="$1" link_target real_folder
  REAL_HOOK_PATH=""
  if [[ -L $file_path ]]; then
    link_target="$(readlink "$file_path")" || link_target=""
    case "$link_target" in
      /*) file_path="$link_target" ;;
      # A relative link starts from the folder the link is in.
      *) file_path="${file_path%/*}/$link_target" ;;
    esac
    if [[ -L $file_path ]]; then
      HOOK_PROBLEM="it is a link to another link. Link it to the file itself"
      return 0
    fi
  fi
  # The / at the end is for a file in the top folder, where nothing else is left.
  if ! real_folder="$(cd -P "${file_path%/*}/" 2>/dev/null && pwd -P)"; then
    HOOK_PROBLEM="the folder it is really in can't be found"
    return 0
  fi
  REAL_HOOK_PATH="$real_folder/${file_path##*/}"
}

# Puts in HOOK_PROBLEM that a hook isn't the user's, or that others can change
# it. In a folder that others can write to, they can replace what is in it. So
# the folder of the file counts too, and so do the hooks folder, dotyard's
# settings folder and the one that is in, which is ~/.config.
#   $1: the real path of the hook
set_write_access_problem() {
  local real_hook_path="$1" checked_path shown_path listing permissions owner
  # The paths that need chmod go-w, with a space between.
  local writable_paths=""
  # -O: the file belongs to this user.
  if [[ ! -O $real_hook_path ]]; then
    HOOK_PROBLEM="the file isn't yours. Read it, then make your own copy of it"
    return 0
  fi
  for checked_path in "$real_hook_path" "${real_hook_path%/*}" "$(resolve_symlinks "$HOOKS_DIR")" \
    "$(resolve_symlinks "$CONFIG_DIR")" "$(resolve_symlinks "${CONFIG_DIR%/*}")"; do
    shown_path="$(shorten_home_path "$checked_path")"
    # Without an answer it isn't sure that the hook is safe, so it doesn't run.
    if ! listing="$(list_permissions "$checked_path")" || [[ -z $listing ]]; then
      HOOK_PROBLEM="can't find out who can write to $shown_path"
      return 0
    fi
    # The first line is, for example: -rwxrw-r-- 1 sam staff 120 ...
    read -r permissions _ owner _ <<<"$listing"
    if [[ ! -O $checked_path && $owner != root ]]; then
      HOOK_PROBLEM="$shown_path belongs to someone else, who could decide what runs as you"
      return 0
    fi
    # Only macOS prints more lines: the access list, which can let others write
    # whatever the permissions say.
    if [[ $listing == *$'\n'* ]]; then
      HOOK_PROBLEM="$shown_path has an access list, which can let others write to it. Look at what is in the hook, then remove the list: chmod -N $shown_path"
      return 0
    fi
    # The permissions are a letter for the kind of file, then three for the owner,
    # three for the group and three for everyone else. Any group that can write
    # counts, also one with the user's own name: there is no simple way to see
    # that nobody else is in it.
    if [[ ${permissions:5:1} == w || ${permissions:8:1} == w ]] &&
      ! list_has_word "$writable_paths" "$shown_path"; then
      writable_paths+="${writable_paths:+ }$shown_path"
    fi
  done
  if [[ -n $writable_paths ]]; then
    HOOK_PROBLEM="others can write to it or to a folder it depends on, so they could decide what runs as you. Look at what is in the hook, then make it only yours: chmod go-w $writable_paths"
  fi
}

# Prints the line of ls -l for a file or folder. It has the same columns on every
# system, and stat doesn't. On macOS the access list follows, one line per rule.
#   $1: the path. A link is followed.
# Exit code: not 0 when ls fails.
list_permissions() {
  if [[ $DOTYARD_OS == macos ]]; then
    # -e prints the access list. The + that ls puts behind the permissions isn't
    # enough: it shows an @ instead when the file also has extra attributes.
    # /bin/ls, because an ls from Homebrew doesn't know -e.
    /bin/ls -ldeL "$1" 2>/dev/null
  else
    ls -ldL "$1" 2>/dev/null
  fi
}

# Says whether a hook knows --dry-run: when it has the line "# dry-run: yes" at
# its top. The text --dry-run somewhere in its code proves nothing.
#   $1: the path of the hook
# Exit code: 0 when it does, 1 when it doesn't.
hook_knows_dry_run() {
  set_hook_header_value dry-run "$1" && [[ $HOOK_HEADER_VALUE == yes ]]
}
