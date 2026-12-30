# Links one config from the dotfiles repo into the home folder.
#
# create_symlink does that, also for dotyard's own command. What is in the way
# is only replaced after asking, or with --force. A file is backed up first.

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
    log error "$tool: $shown_destination is inside the repo (through $(shorten_home_path "$(nearest_linked_parent "$destination_path")")); not touching it"
    return 1
  fi

  clear_the_way_for_link "$tool" "$destination" "$state" || return 1
  create_folder_for_link "$(dirname "$destination_path")"
  if ! run_cmd ln -s "$source_path" "$destination_path"; then
    log error "$tool: couldn't link $shown_destination -> $shown_source"
    # Only then clear_away_file has just moved the user's file aside.
    if [[ $state == file && $FORCE != true ]]; then
      put_back_file "$tool" "$destination" || true
    fi
    return 1
  fi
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

# Backs up a real file, after asking. With --force it is removed without a
# backup.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it was left alone, also because the backup failed.
clear_away_file() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  local backup_path="$destination_path$BACKUP_SUFFIX" shown_backup="$shown_destination$BACKUP_SUFFIX"
  if [[ $FORCE == true ]]; then
    log warn "$tool: --force: replacing the real file $shown_destination, no backup"
    run_cmd rm -f "$destination_path"
    return 0
  fi

  # Never replace an older backup.
  if [[ -e $backup_path || -L $backup_path ]]; then
    log error "$tool: $shown_destination is a real file, and an old backup $shown_backup is in the way; check it, delete it, then run link again"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: back up $shown_destination to $shown_backup and replace it?"
  elif ! ask_yes_or_no "$tool: $shown_destination is a real file. Back it up to $shown_backup and replace it?"; then
    log warn "$tool: left $shown_destination alone"
    return 1
  fi
  if ! run_cmd mv "$destination_path" "$backup_path"; then
    log error "$tool: couldn't back up $shown_destination to $shown_backup; left it alone"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log warn "$tool: backup made: $shown_backup (delete it once you're sure)"
  fi
}

# Puts the user's file back that clear_away_file has just backed up, because the
# link couldn't be made.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it is still in the backup, after saying so.
put_back_file() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  local backup_path="$destination_path$BACKUP_SUFFIX"
  # Never replace something that is there by now.
  if [[ -e $destination_path || -L $destination_path ]] || ! run_cmd mv "$backup_path" "$destination_path"; then
    log error "$tool: couldn't put your file back; it is at $shown_destination$BACKUP_SUFFIX"
    return 1
  fi
  log success "$tool: put your file back at $shown_destination"
}

# Removes a real folder, but only with --force: there is no backup.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 1 when it was left alone.
clear_away_folder() {
  local tool="$1" destination_path="$HOME/$2" shown_destination="~/$2"
  if [[ $FORCE != true ]]; then
    log warn "$tool: $shown_destination is a real folder; left it alone (--force replaces it, with no backup)"
    return 1
  fi
  if is_home_or_config_folder "$destination_path"; then
    log error "$tool: $shown_destination is your home folder or ~/.config itself; never deleted"
    return 1
  fi
  log warn "$tool: --force: deleting the real folder $shown_destination, no backup"
  run_cmd rm -rf "$destination_path"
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
  run_cmd rm -f "$destination_path"
}
