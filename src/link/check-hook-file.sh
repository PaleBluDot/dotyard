# Checks a hook's file before it runs: may it run, can it, and does it know
# --dry-run.

# Why a hook can't run. Set by set_hook_problem.
HOOK_PROBLEM=""

# Puts in HOOK_PROBLEM why a hook must not or can't run. Empty when it is fine.
#   $1: whose hook: GENERAL or PERSONAL
#   $2: the path of the hook
set_hook_problem() {
  local whose="$1" hook_path="$2" shown_path first_characters=""
  shown_path="$(shorten_home_path "$hook_path")"
  HOOK_PROBLEM=""
  if [[ $whose == PERSONAL ]]; then
    set_write_access_problem "$hook_path"
    if [[ -n $HOOK_PROBLEM ]]; then
      return 0
    fi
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
    HOOK_PROBLEM="it has no permission to run; fix it with: chmod +x $shown_path"
  fi
}

# Puts in HOOK_PROBLEM that others can change a personal hook. They would then
# decide what runs as this user. In a folder that others can write to, they can
# replace the file, so the folders count too.
#   $1: the path of the hook
set_write_access_problem() {
  local hook_path="$1" real_folder checked_path
  # The hook can be a link to a file somewhere else.
  real_folder="$(folder_of_real_file "$hook_path")" || real_folder=""
  for checked_path in "$hook_path" "$real_folder" "$PERSONAL_HOOKS_DIR"; do
    if [[ -n $checked_path ]] && others_can_write "$checked_path"; then
      HOOK_PROBLEM="others can write to $(shorten_home_path "$checked_path"), so they could decide what runs as you. Look at what is in the hook, then make it only yours: chmod go-w $(shorten_home_path "$checked_path")"
      return 0
    fi
  done
}

# Says whether someone else than this user and root can write to a file or
# folder.
#   $1: the path. A link is followed.
others_can_write() {
  local path="$1" permissions owner group
  # ls prints, for example: -rwxrw-r-- 1 sam staff 120 ... It has the same
  # columns on every system, and stat doesn't.
  read -r permissions _ owner group _ <<<"$(ls -ldL "$path" 2>/dev/null)"
  if [[ ! -O $path && $owner != root ]]; then
    return 0
  fi
  # The permissions are a letter for the kind of file, then three for the owner,
  # three for the group and three for everyone else.
  if [[ ${permissions:8:1} == w ]]; then
    return 0
  fi
  if [[ ${permissions:5:1} != w ]]; then
    return 1
  fi
  # Many Linux systems give every user a group of their own with the same name,
  # and let it write by default. Nobody else is in there.
  if [[ $group == "$(id -un)" && $group == "$(id -gn)" ]]; then
    return 1
  fi
}

# Says whether a hook knows --dry-run: when its code has that text. In a comment
# it doesn't count, because that can also say that the hook doesn't know it.
#   $1: the path of the hook
hook_knows_dry_run() {
  # A line that starts with --dry-run, or with anything but a comment mark (# or
  # /) and has it further on.
  grep -qE '^[[:space:]]*(--dry-run|[^#/[:space:]].*--dry-run)' "$1"
}
