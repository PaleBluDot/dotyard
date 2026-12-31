# Installs a release of dotyard into INSTALL_FOLDER, ~/.local/share/dotyard.
#
# install_dotyard is the first install, from curl | bash. install_release puts
# one version in place, and dotyard self-update uses it too. A new version is
# downloaded and checked in a folder of its own first, so a download that fails
# never breaks the dotyard that is there.
#
# The old install folder can have files that the user added or changed. So it is
# moved aside first, and only deleted when it is a release that is exactly as it
# was installed. A list of checksums, made at install time, tells.

# Where a new version is downloaded. The name is always the same, so that only
# one install can run at a time, and the next run can find what a stopped one
# left. It never holds anything of the user, so it can always be deleted. It is
# next to INSTALL_FOLDER, so on the same disk: moving a folder is then one step,
# and not a copy that can stop halfway.
readonly INSTALL_DOWNLOAD_FOLDER="$INSTALL_FOLDER.download"

# This file has the path that the old install folder was moved to.
readonly OLD_FOLDER_PATH_FILE="$INSTALL_DOWNLOAD_FOLDER/old-folder-path"

# The name of the list of checksums in an installed release.
readonly INSTALLED_FILES_LIST="installed-files.sha256"

# Prints a line for everything in a folder: the checksum and path of each file,
# and only the path of folders and links. The list of checksums itself is left
# out. Two folders with the same lines have the same files.
#   $1: the folder
# Exit code: not 0 when something can't be read.
print_folder_contents() {
  local folder="$1" path checksum
  (
    cd "$folder" || exit 1
    find . ! -type f || exit 1
    find . -type f ! -path "./$INSTALLED_FILES_LIST" | while IFS= read -r path; do
      checksum="$(calculate_sha256 <"$path")" || exit 1
      echo "$checksum $path"
    done
  ) | LC_ALL=C sort
}

# Saves the list of checksums in a new release, before it is put in place.
#   $1: the folder of the release
# Exit code: 1, after an error message, when that failed.
save_installed_files_list() {
  if ! print_folder_contents "$1" >"$1/$INSTALLED_FILES_LIST"; then
    log error "couldn't save the list of installed files in $1"
    return 1
  fi
}

# Prints why an old install folder has to be kept. Prints nothing when it is a
# release that didn't change since it was installed, so it can be deleted.
#   $1: the folder
print_reason_to_keep() {
  local old_folder="$1" contents
  if [[ -e $old_folder/.git ]]; then
    echo "it is a git clone, which can have work of your own"
  elif [[ ! -s $old_folder/$INSTALLED_FILES_LIST ]]; then
    echo "it has no list of its installed files, so dotyard can't tell whether you changed something"
  elif ! contents="$(print_folder_contents "$old_folder")" ||
    [[ $contents != "$(cat "$old_folder/$INSTALLED_FILES_LIST")" ]]; then
    echo "files in it were added, changed or removed after it was installed"
  fi
}

# Prints a free path next to INSTALL_FOLDER for the old install folder:
# dotyard.old, or dotyard.old-2 and so on when an earlier one is still there.
print_free_old_folder_path() {
  local free_path="$INSTALL_FOLDER.old" number=2
  # -e is false for a link to nothing, so -L asks for that too.
  while [[ -e $free_path || -L $free_path ]]; do
    free_path="$INSTALL_FOLDER.old-$number"
    number=$((number + 1))
  done
  echo "$free_path"
}

# Checks that INSTALL_FOLDER is free, or holds a dotyard that may be moved
# aside: a release, or a clone, which the old installer made. Also checks that
# no other install is busy.
# Exit code: 1, after an error message, when nothing can be installed now.
check_install_folder() {
  local shown_folder
  shown_folder="$(shorten_home_path "$INSTALL_FOLDER")"
  if [[ -e $INSTALL_DOWNLOAD_FOLDER ]]; then
    report_unfinished_install
    return 1
  fi
  if [[ -L $INSTALL_FOLDER ]]; then
    log error "$shown_folder is a link; remove it first"
    return 1
  fi
  if [[ ! -e $INSTALL_FOLDER || -e $INSTALL_FOLDER/.git ]]; then
    return 0
  fi
  # Every released dotyard has a line with its version.
  if ! grep -q '^DOTYARD_VERSION=' "$INSTALL_FOLDER/dotyard" 2>/dev/null; then
    log error "$shown_folder exists and isn't a dotyard install; move it first"
    return 1
  fi
}

# Checks that the dotyard command, ~/.local/bin/dotyard, is free or already
# belongs to this install. --force also replaces a link to another dotyard, but
# never a real file.
# Exit code: 1, after an error message, when it has to stay.
check_command_link() {
  if [[ ! -e $DOTYARD_COMMAND_LINK && ! -L $DOTYARD_COMMAND_LINK ]]; then
    return 0
  fi
  if [[ $(readlink "$DOTYARD_COMMAND_LINK" 2>/dev/null || true) == "$INSTALL_FOLDER/dotyard" ]]; then
    return 0
  fi
  if [[ -L $DOTYARD_COMMAND_LINK && $FORCE == true ]]; then
    return 0
  fi
  log error "$(shorten_home_path "$DOTYARD_COMMAND_LINK") already exists and isn't this install; remove it first"
  return 1
}

# Puts the old install folder back when an install stopped before the new one was
# in place. When there is a new one, it only says where the old one is.
restore_old_folder() {
  local old_folder
  if [[ ! -f $OLD_FOLDER_PATH_FILE ]]; then
    return 0
  fi
  old_folder="$(cat "$OLD_FOLDER_PATH_FILE")"
  if [[ ! -d $old_folder ]]; then
    return 0
  fi
  if [[ -e $INSTALL_FOLDER || -L $INSTALL_FOLDER ]]; then
    log warn "the old dotyard is in $old_folder now"
  elif mv "$old_folder" "$INSTALL_FOLDER"; then
    log warn "the install didn't finish, so the old dotyard is back in $INSTALL_FOLDER"
  else
    log error "the old dotyard is in $old_folder now; move it back by hand to $INSTALL_FOLDER"
  fi
}

# For when INSTALL_DOWNLOAD_FOLDER is already there: puts the old version back
# when a stopped install left none, and says how to go on. Changes nothing in a
# dry run.
report_unfinished_install() {
  if [[ $DRY_RUN != true ]]; then
    restore_old_folder
  fi
  log error "another install of dotyard is running, or was stopped halfway. Wait for it to finish. When none is running, delete its download and try again: rm -rf \"$INSTALL_DOWNLOAD_FOLDER\""
}

# Makes INSTALL_DOWNLOAD_FOLDER. mkdir fails when it is already there, so of two
# installs at the same time only one goes on.
# Sets: DOWNLOAD_FOLDER_IN_USE, so that it is removed when the run stops.
# Exit code: 1, after an error message, when that failed.
create_download_folder() {
  mkdir -p "$(dirname "$INSTALL_FOLDER")" || return 1
  if mkdir "$INSTALL_DOWNLOAD_FOLDER" 2>/dev/null; then
    DOWNLOAD_FOLDER_IN_USE=true
    return 0
  fi
  if [[ -e $INSTALL_DOWNLOAD_FOLDER ]]; then
    report_unfinished_install
  else
    log error "couldn't make the folder $INSTALL_DOWNLOAD_FOLDER"
  fi
  return 1
}

# Removes this run's INSTALL_DOWNLOAD_FOLDER. First puts the old version back
# when the new one didn't get in place. log_run_end also calls this, for a run
# that is stopped.
remove_download_folder() {
  restore_old_folder
  if ! rm -rf "$INSTALL_DOWNLOAD_FOLDER"; then
    log warn "couldn't delete $INSTALL_DOWNLOAD_FOLDER; delete it by hand"
  fi
  DOWNLOAD_FOLDER_IN_USE=false
}

# Moves the old install folder aside and puts a new one in its place. When this
# fails, remove_download_folder puts the old one back.
#   $1: the new folder
# Exit code: 1, after an error message, when that failed.
swap_install_folder() {
  local new_folder="$1" old_folder
  if [[ -e $INSTALL_FOLDER ]]; then
    old_folder="$(print_free_old_folder_path)"
    # Saved before moving, so the next run can find it whatever happens.
    if ! echo "$old_folder" >"$OLD_FOLDER_PATH_FILE" || ! mv "$INSTALL_FOLDER" "$old_folder"; then
      log error "couldn't move the old dotyard out of $INSTALL_FOLDER"
      return 1
    fi
  fi
  # mv would put the new folder inside a folder that is there.
  if [[ -e $INSTALL_FOLDER || -L $INSTALL_FOLDER ]]; then
    log error "something else made $INSTALL_FOLDER during the install, so the new dotyard wasn't put there"
    return 1
  fi
  if ! mv "$new_folder" "$INSTALL_FOLDER"; then
    log error "couldn't move the new dotyard to $INSTALL_FOLDER"
    return 1
  fi
}

# Deletes the old install folder when it is an unchanged release. Otherwise it
# stays where it was moved to, and this says where and why. Call this once the
# new version is in place.
delete_or_keep_old_folder() {
  local old_folder reason_to_keep
  if [[ ! -f $OLD_FOLDER_PATH_FILE ]]; then
    return 0
  fi
  old_folder="$(cat "$OLD_FOLDER_PATH_FILE")"
  reason_to_keep="$(print_reason_to_keep "$old_folder")"
  if [[ -n $reason_to_keep ]]; then
    log warn "kept the old dotyard in $old_folder: $reason_to_keep. Delete it when you don't need it"
  elif ! rm -rf "$old_folder"; then
    # The new version works by now, so this is no reason to call it a failure.
    log warn "couldn't delete the old dotyard in $old_folder; delete it by hand"
  fi
}

# Downloads a release and puts it in INSTALL_FOLDER. Call check_install_folder
# first. Not for a dry run.
#   $1: the version
# Exit code: 1, after an error message, when that failed. What was installed
# before is then still there.
install_release() {
  local version="$1" new_folder="$INSTALL_DOWNLOAD_FOLDER/dotyard-$1" exit_code=0
  create_download_folder || return 1
  log info "downloading dotyard $version"
  if ! download_and_unpack_release "$version" "$INSTALL_DOWNLOAD_FOLDER" ||
    ! save_installed_files_list "$new_folder"; then
    remove_download_folder
    return 1
  fi

  # From here to the end takes a moment. Ctrl-C or a closed terminal must not
  # stop it halfway, because there is no dotyard between the two moves.
  trap '' INT TERM HUP
  if swap_install_folder "$new_folder"; then
    delete_or_keep_old_folder
    # The old folder is dealt with, so there is nothing to put back.
    rm -f "$OLD_FOLDER_PATH_FILE"
  else
    exit_code=1
  fi
  remove_download_folder
  trap - INT TERM HUP
  return "$exit_code"
}

# From curl | bash: installs the latest release and links the dotyard command to
# it. Nothing else is set up: the user runs dotyard next. Stops the run with
# exit code 1 when something is wrong.
install_dotyard() {
  local program
  for program in curl tar; do
    if ! command -v "$program" >/dev/null 2>&1; then
      log error "installing dotyard needs $program; install that first"
      exit 1
    fi
  done
  # Everything that can stop the install is checked before the download.
  check_command_link || exit 1
  check_install_folder || exit 1
  set_latest_version || exit 1

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would install dotyard $LATEST_VERSION to $(shorten_home_path "$INSTALL_FOLDER") and link $(shorten_home_path "$DOTYARD_COMMAND_LINK") to it"
    return 0
  fi
  install_release "$LATEST_VERSION" || exit 1
  run_cmd mkdir -p "$(dirname "$DOTYARD_COMMAND_LINK")"
  run_cmd ln -sfn "$INSTALL_FOLDER/dotyard" "$DOTYARD_COMMAND_LINK"
  check_command_folder_on_path
  log success "dotyard $LATEST_VERSION is installed; run: dotyard init <address of your dotfiles repo>, or dotyard to see how to start"
}
