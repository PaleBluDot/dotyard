# Reads backup.yml, the user's list of what to back up.
#
# It is config/dotyard/backup.yml in the dotfiles repo:
#
#   tools:
#     ssh:
#       paths:
#         - ~/.ssh
#     postgres:
#       machines: [server]          only on these machines. Without it: on all.
#       commands:
#         all.sql: pg_dumpall       the output is saved under this name
#
# read_backup_list turns it into the lists below. dotyard's own settings folder is
# always added. Nothing is copied here.

# What to copy, as full paths without links in the folders above them.
PATHS_TO_BACK_UP=()

# Which outputs to save, each as <tool>/<name>.
COMMANDS_TO_BACK_UP=()

# What is on the list but isn't in the backup, one line each.
MISSING_FROM_BACKUP=""

# Prints this machine's name without its domain.
print_short_hostname() {
  uname -n | cut -d . -f 1
}

# Prints the path of the user's backup.yml.
print_backup_list_path() {
  echo "$DOTYARD_REPO/config/dotyard/backup.yml"
}

# Asks backup.yml a question. Stops the run with exit code 1 when yq can't
# answer it, because half a list would give half a backup.
#   $1: the question, in yq's language. It can use strenv(BACKUP_TOOL),
#       strenv(BACKUP_COMMAND) and strenv(BACKUP_HOSTNAME).
#   $2: the tool (optional)
#   $3: the name of one of its commands (optional)
# Sets: BACKUP_LIST_ANSWER
set_backup_list_answer() {
  if ! BACKUP_LIST_ANSWER="$(
    export BACKUP_TOOL="${2:-}" BACKUP_COMMAND="${3:-}"
    BACKUP_HOSTNAME="$(print_short_hostname)"
    export BACKUP_HOSTNAME
    query_yaml "$1" "$(print_backup_list_path)"
  )"; then
    log error "can't read $(print_backup_list_path)${2:+ (tool $2)}; see docs/backup.md"
    exit 1
  fi
}

# Stops the run with exit code 1 when a name can't be used as a file name.
#   $1: the name of a tool or a command in backup.yml
check_backup_name() {
  # In a variable, because Bash versions disagree on quotes after =~.
  local name_pattern='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  if [[ ! $1 =~ $name_pattern ]]; then
    log error "backup.yml: \"$1\" can't be a file name; use letters, digits, dots, - and _"
    exit 1
  fi
}

# Adds one line to MISSING_FROM_BACKUP and warns about it.
#   $1: what is missing, and why
report_missing_from_backup() {
  MISSING_FROM_BACKUP+="$1"$'\n'
  log warn "not backed up: $1"
}

# Prints the full path for a path in backup.yml. Links in the folders above it
# are followed, so the backup has the place where the file really is. When the
# path itself is a link, it stays a link.
#   $1: the path, starting with /, ~/ or $HOME/
print_path_to_back_up() {
  local path="$1" parent_folder
  case "$path" in
    "~/"*) path="$HOME/${path:2}" ;;
    # The text $HOME, as people write it in YAML, not its value.
    "\$HOME/"*) path="$HOME/${path:6}" ;;
  esac
  path="${path%/}"
  parent_folder="$(print_real_path "$(dirname "$path")")"
  # Without its slash, a parent of / doesn't become //.
  echo "${parent_folder%/}/$(basename "$path")"
}

# Adds one path to PATHS_TO_BACK_UP, and sets BACKUP_NEEDS_ROOT when it has
# files of others. Stops the run with exit code 1 for a path that can't work.
#   $1: the tool
#   $2: the path, as in backup.yml
add_path_to_back_up() {
  local tool="$1" listed_path="$2" path nearest_path
  case "$listed_path" in
    "~/"?* | "\$HOME/"?* | /?*) ;;
    *)
      log error "backup.yml: $tool: \"$listed_path\" has to start with ~/ or /"
      exit 1
      ;;
  esac
  if path_has_dot_folders "$listed_path"; then
    log error "backup.yml: $tool: \"$listed_path\" can't have . or .. in it"
    exit 1
  fi
  path="$(print_path_to_back_up "$listed_path")"

  case "$BACKUP_FOLDER/" in
    "$path/"*)
      log error "the backup folder is inside $path, which it has to copy; use another folder"
      exit 1
      ;;
  esac

  nearest_path="$(nearest_existing_path "$path")"
  if [[ $nearest_path != "$path" && -d $nearest_path && ! -x $nearest_path ]]; then
    # We can't look in the folder above it. Root can: copy_one_path checks
    # again whether it exists.
    BACKUP_NEEDS_ROOT=true
  elif [[ $nearest_path != "$path" ]]; then
    report_missing_from_backup "$path ($tool): it isn't on this machine"
    return 0
  elif has_files_of_others "$path"; then
    BACKUP_NEEDS_ROOT=true
  fi
  PATHS_TO_BACK_UP+=("$path")
}

# Fills PATHS_TO_BACK_UP and COMMANDS_TO_BACK_UP for this machine. Stops the run
# with exit code 1 when backup.yml is missing, wrong, or has nothing for it.
read_backup_list() {
  local tool path command_name tools_here
  require_dotfiles_repo
  if [[ ! -f $(print_backup_list_path) ]]; then
    log error "there is no list of what to back up: config/dotyard/backup.yml in your dotfiles repo; see docs/backup.md"
    exit 1
  fi
  if ! command -v yq >/dev/null 2>&1; then
    log error "yq is not installed; run: dotyard doctor"
    exit 1
  fi

  # A tool without machines: counts for the machine this runs on.
  set_backup_list_answer '.tools // {} | to_entries | .[] |
    select((.value.machines // [strenv(BACKUP_HOSTNAME)]) | any_c(. == strenv(BACKUP_HOSTNAME))) | .key'
  tools_here="$BACKUP_LIST_ANSWER"

  while IFS= read -r tool; do
    # An empty answer still gives one empty line.
    [[ -n $tool ]] || continue
    check_backup_name "$tool"

    set_backup_list_answer '.tools[strenv(BACKUP_TOOL)].paths // [] | .[]' "$tool"
    while IFS= read -r path; do
      [[ -n $path ]] || continue
      add_path_to_back_up "$tool" "$path"
    done <<<"$BACKUP_LIST_ANSWER"

    set_backup_list_answer '.tools[strenv(BACKUP_TOOL)].commands // {} | keys | .[]' "$tool"
    while IFS= read -r command_name; do
      [[ -n $command_name ]] || continue
      check_backup_name "$command_name"
      COMMANDS_TO_BACK_UP+=("$tool/$command_name")
    done <<<"$BACKUP_LIST_ANSWER"
  done <<<"$tools_here"

  if [[ ${#PATHS_TO_BACK_UP[@]} -eq 0 && ${#COMMANDS_TO_BACK_UP[@]} -eq 0 ]]; then
    log error "backup.yml has nothing to back up on this machine ($(print_short_hostname))"
    exit 1
  fi

  # dotyard's settings say which tools this machine uses, so a backup always has
  # them. The whole folder: it can also have hooks. A new machine has none yet.
  if [[ -d $CONFIG_DIR ]]; then
    add_path_to_back_up "dotyard's settings" "$CONFIG_DIR"
  fi
}
