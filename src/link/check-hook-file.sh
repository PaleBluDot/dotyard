# Decides whether a hook may run. A hook does anything the user can do, so
# dotyard only runs one that is the user's own and that nobody else can change.

# Why a hook can't run. Set by check_hook_can_run.
HOOK_PROBLEM=""

# Puts in HOOK_PROBLEM why a hook must not or can't run. Empty when it is fine.
#   $1: the path of the hook
check_hook_can_run() {
  local hook_path="$1" first_characters=""
  HOOK_PROBLEM=""
  set_write_access_problem "$hook_path"
  if [[ -n $HOOK_PROBLEM ]]; then
    return 0
  fi
  if [[ ! -r $hook_path ]]; then
    HOOK_PROBLEM="it can't be read"
    return 0
  fi
  # dotyard starts Bash for a .sh file. Any other file has to start by itself.
  if [[ $hook_path == *.sh ]]; then
    return 0
  fi
  IFS= read -r -n 2 first_characters <"$hook_path" || true
  if [[ $first_characters != '#!' ]]; then
    HOOK_PROBLEM="it has no #! line, so it isn't clear which program runs it"
  elif [[ ! -x $hook_path ]]; then
    HOOK_PROBLEM="it has no permission to run; fix it with: chmod +x $(shorten_home_path "$hook_path")"
  fi
}

# Puts in HOOK_PROBLEM that a hook isn't the user's, or that others can change
# it. In a folder that others can write to, they can replace the file, so its
# folders count too, up to dotyard's settings folder.
#   $1: the path of the hook
set_write_access_problem() {
  local hook_path="$1" real_folder checked_path
  # -O: the file belongs to this user. A link is followed.
  if [[ ! -O $hook_path ]]; then
    HOOK_PROBLEM="the file isn't yours. Read it, then make your own copy of it"
    return 0
  fi
  # The hook can be a link to a file somewhere else.
  real_folder="$(folder_of_real_file "$hook_path")" || real_folder=""
  for checked_path in "$hook_path" "$real_folder" "$HOOKS_DIR" "$CONFIG_DIR"; do
    if [[ -n $checked_path ]] && others_can_write "$checked_path"; then
      HOOK_PROBLEM="others can write to $(shorten_home_path "$checked_path"), so they could decide what runs as you. Look at what is in the hook, then make it only yours: chmod go-w $(shorten_home_path "$checked_path")"
      return 0
    fi
  done
}

# Says whether someone else than this user and root can write to a file or
# folder. Any group that can write counts, also one with the user's own name:
# there is no simple way to see that nobody else is in it.
#   $1: the path. A link is followed.
# Exit code: 0 when others can write to it, 1 when they can't.
others_can_write() {
  local path="$1" permissions owner
  # ls prints, for example: -rwxrw-r-- 1 sam staff 120 ... It has the same
  # columns on every system, and stat doesn't.
  read -r permissions _ owner _ <<<"$(ls -ldL "$path" 2>/dev/null)"
  if [[ ! -O $path && $owner != root ]]; then
    return 0
  fi
  # The permissions are a letter for the kind of file, then three for the owner,
  # three for the group and three for everyone else.
  if [[ ${permissions:5:1} == w || ${permissions:8:1} == w ]]; then
    return 0
  fi
  return 1
}

# Says whether a hook knows --dry-run: when it has the line "# dry-run: yes" at
# its top. The text --dry-run somewhere in its code proves nothing.
#   $1: the path of the hook
# Exit code: 0 when it does, 1 when it doesn't.
hook_knows_dry_run() {
  set_hook_header_value dry-run "$1" && [[ $HOOK_HEADER_VALUE == yes ]]
}
