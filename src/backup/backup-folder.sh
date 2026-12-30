# What backup and restore share: how a backup folder is laid out and read.
#
# A backup folder holds:
#   files/          the copied files, each at its full path: files/etc/hosts
#   commands/       the saved output of commands: commands/<tool>/<name>
#   file-list.tsv   one line for everything in files/, with tabs between the
#                   fields: file, folder or link, then its permissions, its owner
#                   as user:group, and its full path. The owner is kept as a
#                   name, because its number can change with a reinstall.
#   RESTORE.md      how to put it all back, written for the user
#   SHA256SUMS      a checksum of every file above. It is written last, so a
#                   folder without it is a backup that never finished.

# The backup folder of this run, as a full path. Set by cmd_backup and
# cmd_restore.
BACKUP_FOLDER=""

# true when the backup has files that belong to someone else, such as root.
# Reading and copying them then goes through sudo.
BACKUP_NEEDS_ROOT=false

# How to ask stat about a file: GNU and BSD (macOS) want other options. The
# format gives the permissions, the user's name and number, the group's name and
# number, and the path, with tabs between them. Set by set_stat_options.
STAT_OPTION=""
STAT_FORMAT=""

# Sets STAT_OPTION and STAT_FORMAT for the stat on this system.
set_stat_options() {
  if stat -c %a / >/dev/null 2>&1; then
    STAT_OPTION="-c"
    STAT_FORMAT=$'%a\t%U\t%u\t%G\t%g\t%n'
  else
    STAT_OPTION="-f"
    STAT_FORMAT=$'%Mp%Lp\t%Su\t%u\t%Sg\t%g\t%N'
  fi
}

# Runs a command, through sudo when it needs root. Unlike run_cmd it prints
# nothing about it, and it also runs in a dry run, but then without sudo. So in a
# dry run only use it for commands that read.
#   $1: true when the command needs root
#   $2 and on: the command and its arguments
# Exit code: the command's.
run_with_sudo_if() {
  local needs_root="$1"
  shift
  # </dev/null: the callers read a list in a loop, and the command must not
  # read from that list. sudo asks for a password on the terminal itself.
  if [[ $needs_root == true && $EUID -ne 0 && $DRY_RUN != true ]]; then
    sudo "$@" </dev/null
  else
    "$@" </dev/null
  fi
}

# Asks for the sudo password, so that the sudo calls after this don't ask again.
# Asks nothing when sudo needs no password.
# Never call it in a dry run. Stops the run with exit code 1 when it is refused.
#   $1: why sudo is needed, for the message
ask_sudo_for_backup_files() {
  if [[ $EUID -eq 0 ]]; then
    return 0
  fi
  # </dev/null: sudo can otherwise take what the user typed already, such as the
  # answer to the next question. It asks for a password on the terminal itself.
  if ! ask_sudo_password_because "$1" </dev/null; then
    log error "sudo was refused; nothing changed"
    exit 1
  fi
}

# Prints a path in full, with the links in it followed. The last parts of the
# path don't have to exist yet.
#   $1: the path, full or relative
print_real_path() {
  local path="$1" existing_part
  case "$path" in
    /*) ;;
    *) path="$PWD/$path" ;;
  esac
  existing_part="$(nearest_existing_path "$path")"
  echo "$(resolve_symlinks "$existing_part")${path#"$existing_part"}"
}

# Says whether a path has a folder named . or .. in it.
#   $1: the path
path_has_dot_folders() {
  case "$1/" in
    */./* | */../*) return 0 ;;
    *) return 1 ;;
  esac
}

# Says whether a file, or anything in a folder, belongs to someone else.
#   $1: the path
has_files_of_others() {
  local first_file_of_others
  # || true: find complains about folders it can't read, and head ends find
  # early. Neither matters: a folder we can't read isn't ours, so it is found.
  first_file_of_others="$(find "$1" ! -user "$(id -u)" -print 2>/dev/null | head -n 1)" || true
  [[ -n $first_file_of_others ]]
}

# Prints the lines of file-list.tsv for one kind of thing in files/, sorted by
# path, so a folder comes before what is in it.
#   $1: the kind, as in file-list.tsv: file, folder or link
#   $2: the letter find uses for that kind
# Exit code: not 0 when something can't be read.
print_file_list_of_kind() {
  local kind="$1" find_letter="$2"
  # find never follows links here, so every path is really inside files/.
  # awk drops the numbers, except for a user or group that has no name. The path
  # is cut out by its position, because it can have tabs of its own.
  (
    cd "$BACKUP_FOLDER" &&
      run_with_sudo_if "$BACKUP_NEEDS_ROOT" find files -type "$find_letter" \
        -exec stat "$STAT_OPTION" "$STAT_FORMAT" {} +
  ) | LC_ALL=C awk -v kind="$kind" '
    BEGIN { FS = "\t"; OFS = "\t" }
    {
      user = ($2 == "UNKNOWN") ? $3 : $2
      group = ($4 == "UNKNOWN") ? $5 : $4
      path_start = length($1 FS $2 FS $3 FS $4 FS $5 FS "files") + 1
      path = substr($0, path_start)
      # The files folder itself has nothing left here.
      if (path != "") print kind, $1, user ":" group, path
    }' | LC_ALL=C sort -t $'\t' -k 4
}

# Prints a new file-list.tsv for what is in files/ now. Folders come first, so
# that restore makes them before it needs them.
# Exit code: not 0 when something can't be read.
print_file_list() {
  print_file_list_of_kind folder d &&
    print_file_list_of_kind file f &&
    print_file_list_of_kind link l
}

# Prints a new SHA256SUMS for what is in the backup folder now, sorted by path.
# Exit code: not 0 when a file can't be read.
print_backup_checksums() {
  local -a checksum_command
  # macOS has shasum. Both print the same lines.
  if command -v sha256sum >/dev/null 2>&1; then
    checksum_command=(sha256sum)
  else
    checksum_command=(shasum -a 256)
  fi
  (
    cd "$BACKUP_FOLDER" &&
      run_with_sudo_if "$BACKUP_NEEDS_ROOT" find . -type f ! -path ./SHA256SUMS \
        -exec "${checksum_command[@]}" {} +
  ) | LC_ALL=C sort -k 2
}
