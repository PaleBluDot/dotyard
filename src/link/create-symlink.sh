# Links one config from the dotfiles repo into the home folder.
#
# create_symlink does that, also for dotyard's own command. What is in the way
# is only replaced after asking, or with --force. A file or folder is backed up first.
# --force makes no backup of a file, but it does of a folder: that can hold a lot.
#
# Nothing is deleted before the link is there. What is in the way is first moved
# aside in its own folder, and goes back when the link can't be made or when a
# signal stops dotyard: Ctrl-C, or output that nobody reads any more, as with
# "dotyard link | head". secret-files.sh uses the same functions.

# What was moved aside: the place it came from, and where it is now. Both are empty
# when nothing is.
MOVED_FROM=""
MOVED_TO=""

# true while a signal has to undo a replacement first. run_cmd looks at this too,
# because it has a trap of its own for Ctrl-C.
REPLACEMENT_IN_PROGRESS=false

# Makes a link in the home folder. A link that is already right is left alone.
#   $1: the tool, for messages
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
# Exit code: 1 when the link isn't in place afterwards.
create_symlink() {
  local tool="$1" source_path="$2" destination="$3"
  local destination_path="$HOME/$destination" shown_destination="~/$destination"
  # For messages: the path from the repo, config/git/gitconfig.
  local shown_source="${source_path#"$DOTYARD_REPO"/}" state

  if [[ ! -e $source_path ]]; then
    log error "$tool: source $shown_source doesn't exist"
    return 1
  fi

  state="$(print_link_state "$source_path" "$destination_path")"
  # A dry run hasn't really replaced a link to a whole folder. After a real run
  # the new folder would be empty. See replace-folder-links.sh.
  if is_under_replaced_folder_link "$destination_path"; then
    state=missing
  fi
  log debug "$tool: $shown_destination is $state"
  restrict_private_folder "$tool" "$(dirname "$destination_path")"

  if [[ $state == linked || $state == linked-parent ]]; then
    report_already_linked "$tool" "$destination" "$state"
    return 0
  fi

  # When the folder is really in the repo, through a linked folder, whatever is
  # there belongs to the repo. Changing it would change the repo.
  if is_inside_dotfiles_repo "$(dirname "$destination_path")" && ! is_under_replaced_folder_link "$destination_path"; then
    set_folder_link_problem "$tool" "$destination_path"
    log error "${FOLDER_LINK_PROBLEM:-$tool: $shown_destination is inside the repo (through $(shorten_home_path "$(nearest_linked_parent "$destination_path")")); not touching it}"
    return 1
  fi

  clear_the_way_for_link "$tool" "$destination" "$state" || return 1
  create_folder_for_link "$(dirname "$destination_path")"
  if ! run_cmd ln -s "$source_path" "$destination_path"; then
    log error "$tool: couldn't link $shown_destination -> $shown_source"
    put_back_what_was_moved || true
    return 1
  fi
  delete_what_was_moved
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: linked $shown_destination -> $shown_source"
    show_link_details "$destination_path"
  fi
}

# With --verbose, shows a link as ls -l does.
#   $1: the full path of the link
show_link_details() {
  if [[ $VERBOSE == true ]]; then
    print_result "$(ls -ld "$1")"
  fi
}

# Says that a link was already there.
#   $1: the tool
#   $2: the destination, a path in the home folder
#   $3: the state: linked or linked-parent
report_already_linked() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2" linked_folder
  if [[ $3 == linked ]]; then
    log unchanged "$tool: already linked: $shown_destination"
    show_link_details "$destination_path"
  else
    linked_folder="$(nearest_linked_parent "$destination_path")"
    log unchanged "$tool: already linked: $shown_destination (through the linked folder $(shorten_home_path "$linked_folder"))"
    show_link_details "$linked_folder"
  fi
}

# Moves or removes what is in the way of a new link.
#   $1: the tool
#   $2: the destination, a path in the home folder
#   $3: the state of the link, see link-state.sh
# Exit code: 1 when it was left alone.
clear_the_way_for_link() {
  case "$3" in
    missing) ;;
    file) clear_away_file "$1" "$2" ;;
    folder) clear_away_folder "$1" "$2" ;;
    elsewhere | broken) clear_away_other_link "$1" "$2" ;;
  esac
}

# Moves something aside in its own folder, to make room for a link or a file.
#   $1: the tool
#   $2: the full path
#   $3: the full path to move it to. With the backup suffix it is a backup, and
#       delete_what_was_moved keeps it.
# Exit code: 1 when it is still in its place, after saying so.
move_aside() {
  local tool="$1" path="$2" new_path="$3"
  if [[ $DRY_RUN == true ]]; then
    run_cmd mv "$path" "$new_path"
    return 0
  fi
  # mv would replace a file that is there, or go inside a folder.
  if [[ -e $new_path || -L $new_path ]]; then
    log error "$tool: $(shorten_home_path "$new_path") is in the way; check it and move it away. Left $(shorten_home_path "$path") alone"
    return 1
  fi
  undo_replacement_when_stopped
  MOVED_FROM="$path"
  MOVED_TO="$new_path"
  if ! run_cmd mv "$path" "$new_path"; then
    log error "$tool: couldn't move $(shorten_home_path "$path") to $(shorten_home_path "$new_path"); left it alone"
    put_back_what_was_moved || true
    return 1
  fi
}

# Prints where to move something that --force replaces: in the same folder, so that
# moving it back can't fail halfway. $$ is the number of this process.
#   $1: the full path
print_temporary_place() {
  echo "$1.dotyard-$$"
}

# Puts back what was moved aside, because the new link or file couldn't be made.
# Does nothing when nothing was moved.
# Exit code: 1 when it isn't back, after saying where it is.
put_back_what_was_moved() {
  local moved_from="$MOVED_FROM" moved_to="$MOVED_TO" is_back=true
  if [[ -n $moved_to && (-e $moved_to || -L $moved_to) ]]; then
    # Never replace something that is there by now. Not with run_cmd, which prints
    # something first: the file goes back before any message. A dry run never gets
    # here, because it moves nothing.
    if [[ -L $moved_from && -e $moved_from ]]; then
      # Ctrl-C came when the new link was just made.
      log warn "$(shorten_home_path "$moved_from") is a link now; what was there is at $(shorten_home_path "$moved_to")"
      is_back=false
    elif [[ -e $moved_from || -L $moved_from ]] || ! mv "$moved_to" "$moved_from"; then
      log error "couldn't put $(shorten_home_path "$moved_from") back; what was there is now at $(shorten_home_path "$moved_to")"
      is_back=false
    else
      log warn "put back what was at $(shorten_home_path "$moved_from")"
    fi
  fi
  forget_what_was_moved
  [[ $is_back == true ]]
}

# Deletes what was moved aside, now that the new link or file is there. A backup
# stays. Does nothing when nothing was moved.
delete_what_was_moved() {
  if [[ -n $MOVED_TO && $MOVED_TO != "$MOVED_FROM$BACKUP_SUFFIX" ]] && ! run_cmd rm -rf "$MOVED_TO"; then
    log warn "couldn't delete all of what was at $(shorten_home_path "$MOVED_FROM"); the rest is at $(shorten_home_path "$MOVED_TO")"
  fi
  forget_what_was_moved
}

# Ends a replacement: a signal just stops dotyard again. During dotyard add, a signal
# also has to undo the copy in the repo. Then add calls this again when it is done.
forget_what_was_moved() {
  MOVED_FROM=""
  MOVED_TO=""
  if [[ -n $TOOL_TO_UNDO ]]; then
    return 0
  fi
  REPLACEMENT_IN_PROGRESS=false
  trap - INT PIPE
  stop_at_signals
}

# From here on, Ctrl-C and the other signals that stop dotyard first undo a
# replacement that isn't finished.
undo_replacement_when_stopped() {
  REPLACEMENT_IN_PROGRESS=true
  # The numbers are the exit codes that Bash gives for these signals.
  trap 'undo_replacement_and_stop 130' INT
  trap 'undo_replacement_and_stop 143' TERM
  trap 'undo_replacement_and_stop 129' HUP
  # The output is closed, as when the program after a | has stopped.
  trap 'undo_replacement_and_stop 141' PIPE
}

# Runs when a signal stops dotyard during a replacement.
#   $1: the exit code
undo_replacement_and_stop() {
  undo_unfinished_replacement
  exit "$1"
}

# Puts back what was moved aside, takes the copy that dotyard add made out of the repo
# again, and deletes a half-made file with secrets. Does nothing without an unfinished
# replacement.
undo_unfinished_replacement() {
  if [[ $REPLACEMENT_IN_PROGRESS != true ]]; then
    return 0
  fi
  # A second Ctrl-C must not stop this halfway, and neither must a message that
  # nobody can read any more.
  trap '' INT TERM HUP PIPE
  # || true: a message that can't be printed must not stop the rest.
  undo_copy_into_repo || true
  # This only prints something when it fails.
  remove_new_secret_file || true
  put_back_what_was_moved || true
}

# Backs up a real file, after asking. With --force there is no backup, and it is
# deleted once the link is there.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it was left alone, also because the backup failed.
clear_away_file() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  if [[ $FORCE == true ]]; then
    log warn "$tool: --force: replacing the real file $shown_destination, no backup"
    move_aside "$tool" "$destination_path" "$(print_temporary_place "$destination_path")"
    return
  fi
  move_to_backup "$tool" "$2" file
}

# Moves a real file or folder to a backup next to it, after asking. --force doesn't
# ask.
#   $1: the tool
#   $2: the destination, a path in the home folder
#   $3: file or folder, for the messages
# Exit code: 1 when it was left alone, also because the backup failed.
move_to_backup() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2" kind="$3"
  local backup_path="$destination_path$BACKUP_SUFFIX" shown_backup="$shown_destination$BACKUP_SUFFIX"
  # Never replace an older backup.
  if [[ -e $backup_path || -L $backup_path ]]; then
    log error "$tool: $shown_destination is a real $kind, and an old backup $shown_backup is in the way; check it, move it away, then run dotyard again"
    return 1
  fi
  if [[ $FORCE == true ]]; then
    log debug "$tool: --force: backing up $shown_destination without asking"
  elif [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: back up $shown_destination to $shown_backup and replace it?"
  elif ! ask_yes_or_no "$tool: $shown_destination is a real $kind. Back it up to $shown_backup and replace it?"; then
    log warn "$tool: left $shown_destination alone"
    return 1
  fi
  if ! move_aside "$tool" "$destination_path" "$backup_path"; then
    log error "$tool: couldn't back up $shown_destination to $shown_backup"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log warn "$tool: backup made: $shown_backup (delete it once you're sure)"
  fi
}

# Moves a real folder to a backup, after asking. It is never deleted, also not with
# --force.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it was left alone.
clear_away_folder() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  check_folder_is_without_dotfiles_repo "$tool" "$destination_path" || return 1
  if is_home_or_config_folder "$destination_path"; then
    log error "$tool: $shown_destination is your home folder or ~/.config itself; never deleted"
    return 1
  fi
  move_to_backup "$tool" "$2" folder
}

# Removes a link to something else, after asking.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it was left alone.
clear_away_other_link() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2" link_target
  link_target="$(readlink "$destination_path")"
  if [[ $FORCE != true && $DRY_RUN == true ]]; then
    log info "dry run, would ask: replace the symlink $shown_destination (now -> $link_target)?"
  elif [[ $FORCE != true ]] && ! ask_yes_or_no "$tool: $shown_destination links to $link_target. Replace it?"; then
    log warn "$tool: left $shown_destination alone"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log info "$tool: replacing the symlink $shown_destination (was -> $link_target)"
  fi
  move_aside "$tool" "$destination_path" "$(print_temporary_place "$destination_path")"
}
