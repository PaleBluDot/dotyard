# Reads backup.conf, the user's list of what to back up.
#
# It is config/dotyard/backup.conf in the dotfiles repo, in the format of the
# other .conf files (see docs/backup.md):
#
#   [[ssh]]
#   path = ~/.ssh
#
#   [[postgres]]
#   machines = server laptop           only on these machines. Without it: on all.
#   command.all.sql = pg_dumpall       the output is saved as all.sql
#
# read_backup_list turns it into the lists below. dotyard's own settings folder is
# always added. Nothing is copied here.

# What to copy, as full paths without links in the folders above them.
PATHS_TO_BACK_UP=()

# Which outputs to save, each as <tool>/<name>, and the commands that print them.
# Number 3 in both lists is about the same command.
COMMANDS_TO_BACK_UP=()
COMMAND_LINES_TO_BACK_UP=()

# What is on the list but isn't in the backup, one line each.
MISSING_FROM_BACKUP=""

# Prints this machine's name without its domain.
print_short_hostname() {
  uname -n | cut -d . -f 1
}

# Prints the path of the user's backup.conf.
print_backup_list_path() {
  echo "$DOTYARD_REPO/config/dotyard/backup.conf"
}

# What backup.conf says, as lines of: tool, path, and of: tool, name, command. With
# CONF_SEPARATOR between the parts. Set by read_backup_list_file.
LISTED_PATHS=""
LISTED_COMMANDS=""

# The tools that aren't for this machine, one per line. Set by
# read_backup_list_file.
TOOLS_FOR_OTHER_MACHINES=""

# The mistakes in backup.conf, one line each. Set by read_backup_list_file.
BACKUP_LIST_MISTAKES=""

# Reads backup.conf into the variables above. It shows nothing: what a mistake means
# depends on the command that reads the file.
# Exit code: 1 when there is a mistake in it.
read_backup_list_file() {
  local line line_number=0 tool="" seen_lines=$'\n' mistake
  BACKUP_LIST_MISTAKES=""
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    mistake=""
    split_conf_line "$line"
    case "$LINE_KIND" in
      empty | comment) continue ;;
      section)
        tool="$LINE_SECTION"
        if ! is_backup_name "$tool"; then
          mistake="\"$tool\" can't be a file name; use letters, digits, dots, - and _"
        elif is_line_in_list "[[$tool]]" "$seen_lines"; then
          mistake="[[$tool]] is in the file twice"
        fi
        seen_lines+="[[$tool]]"$'\n'
        ;;
      value)
        if [[ -z $tool ]]; then
          mistake="$LINE_KEY comes before the first [[section]]"
        elif [[ $LINE_KEY != path ]] && is_line_in_list "$tool $LINE_KEY" "$seen_lines"; then
          mistake="$LINE_KEY is in [[$tool]] twice"
        else
          keep_backup_line "$tool"
          mistake="$LINE_MISTAKE"
        fi
        seen_lines+="$tool $LINE_KEY"$'\n'
        ;;
      *) mistake="this must be a [[section]], a \"key = value\" or a # comment" ;;
    esac
    if [[ -n $mistake ]]; then
      BACKUP_LIST_MISTAKES+="backup.conf:$line_number: $mistake"$'\n'
    fi
  done <"$(print_backup_list_path)"
  [[ -z $BACKUP_LIST_MISTAKES ]]
}

# Keeps the "key = value" line that split_conf_line split last.
#   $1: the tool it belongs to
# Sets: LINE_MISTAKE, empty when the line is fine.
keep_backup_line() {
  local tool="$1" command_name
  LINE_MISTAKE=""
  case "$LINE_KEY" in
    path)
      find_backup_path_mistake "$LINE_VALUE"
      if [[ -z $LINE_MISTAKE ]]; then
        LISTED_PATHS+="$tool$CONF_SEPARATOR$LINE_VALUE"$'\n'
      fi
      ;;
    machines)
      # A name with a comma behind it would never match, and the tool would be left
      # out of the backup without a word. A tab is as good as a space.
      if [[ $LINE_VALUE == *,* ]]; then
        LINE_MISTAKE="machines has a comma in it; put spaces between the names"
      elif ! list_has_word "${LINE_VALUE//$'\t'/ }" "$(print_short_hostname)"; then
        TOOLS_FOR_OTHER_MACHINES+="$tool"$'\n'
      fi
      ;;
    command.*)
      command_name="${LINE_KEY#command.}"
      if is_backup_name "$command_name"; then
        LISTED_COMMANDS+="$tool$CONF_SEPARATOR$command_name$CONF_SEPARATOR$LINE_VALUE"$'\n'
      else
        LINE_MISTAKE="\"$command_name\" can't be a file name; use letters, digits, dots, - and _"
      fi
      ;;
    *) LINE_MISTAKE="unknown key $LINE_KEY; use path, machines or command.<file name>" ;;
  esac
}

# Looks for a mistake in a path of backup.conf.
#   $1: the path, as in the file
# Sets: LINE_MISTAKE when there is one.
find_backup_path_mistake() {
  case "$1" in
    "~/"?* | "\$HOME/"?* | /?*) ;;
    *)
      LINE_MISTAKE="\"$1\" has to start with ~/ or /"
      return 0
      ;;
  esac
  if path_has_dot_folders "$1"; then
    LINE_MISTAKE="\"$1\" can't have . or .. in it"
  fi
}

# Says whether a name can be used as a file name in the backup.
#   $1: the name of a tool or a command in backup.conf
is_backup_name() {
  # In a variable, because Bash versions disagree on quotes after =~.
  local name_pattern='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  [[ $1 =~ $name_pattern ]]
}

# Adds one line to MISSING_FROM_BACKUP and warns about it.
#   $1: what is missing, and why
report_missing_from_backup() {
  MISSING_FROM_BACKUP+="$1"$'\n'
  log warn "not backed up: $1"
}

# Prints the full path for a path in backup.conf. Links in the folders above it
# are followed, so the backup has the place where the file really is. When the
# path itself is a link, it stays a link.
#   $1: the path, starting with /, ~/ or $HOME/
print_path_to_back_up() {
  local path="$1" parent_folder
  case "$path" in
    "~/"*) path="$HOME/${path:2}" ;;
    # The text $HOME, as people write it in the file, not its value.
    "\$HOME/"*) path="$HOME/${path:6}" ;;
  esac
  path="${path%/}"
  parent_folder="$(print_real_path "$(dirname "$path")")"
  # Without its slash, a parent of / doesn't become //.
  echo "${parent_folder%/}/$(basename "$path")"
}

# Adds one path to PATHS_TO_BACK_UP, and sets BACKUP_NEEDS_ROOT when it has
# files of others. Stops the run with exit code 1 when the backup folder is in it.
#   $1: the tool
#   $2: the path, as in backup.conf
add_path_to_back_up() {
  local tool="$1" listed_path="$2" path nearest_path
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

# Fills the lists at the top of this file for this machine. Stops the run with
# exit code 1 when backup.conf is missing, wrong, or has nothing for it.
read_backup_list() {
  local tool path command_name command_line mistake
  require_dotfiles_repo
  if [[ ! -f $(print_backup_list_path) ]]; then
    log error "there is no list of what to back up: config/dotyard/backup.conf in your dotfiles repo; see docs/backup.md"
    exit 1
  fi
  if [[ ! -r $(print_backup_list_path) ]]; then
    log error "can't read $(print_backup_list_path)"
    exit 1
  fi
  # Half a list would give half a backup, so any mistake stops the run.
  if ! read_backup_list_file; then
    while IFS= read -r mistake; do
      log error "$mistake"
    done <<<"${BACKUP_LIST_MISTAKES%$'\n'}"
    log error "nothing was backed up; correct $(print_backup_list_path) first (see docs/backup.md)"
    exit 1
  fi

  # Only now is it known which tools are for this machine: a machines line can
  # come after the paths. An empty list still gives one empty line.
  while IFS="$CONF_SEPARATOR" read -r tool path; do
    if [[ -n $tool ]] && ! is_line_in_list "$tool" "$TOOLS_FOR_OTHER_MACHINES"; then
      add_path_to_back_up "$tool" "$path"
    fi
  done <<<"$LISTED_PATHS"
  while IFS="$CONF_SEPARATOR" read -r tool command_name command_line; do
    if [[ -n $tool ]] && ! is_line_in_list "$tool" "$TOOLS_FOR_OTHER_MACHINES"; then
      COMMANDS_TO_BACK_UP+=("$tool/$command_name")
      COMMAND_LINES_TO_BACK_UP+=("$command_line")
    fi
  done <<<"$LISTED_COMMANDS"

  if [[ ${#PATHS_TO_BACK_UP[@]} -eq 0 && ${#COMMANDS_TO_BACK_UP[@]} -eq 0 ]]; then
    log error "backup.conf has nothing to back up on this machine ($(print_short_hostname))"
    exit 1
  fi

  # dotyard's settings say which tools this machine uses, so a backup always has
  # them. The whole folder: it can also have hooks. A new machine has none yet.
  if [[ -d $CONFIG_DIR ]]; then
    add_path_to_back_up "dotyard's settings" "$CONFIG_DIR"
  fi
}
