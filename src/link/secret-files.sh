# Puts config files with secrets in their place.
#
# The file in the repo has references such as {{ secret://vault/item/field }}, and
# passwords/fill-in-secrets.sh gets the values from the password manager. dotyard
# writes a copy with the real values outside the repo, which only the user can
# read. It is never a link: the values must not get into the repo.

# The first line of every file that dotyard fills in.
readonly GENERATED_FILE_LINE="# GENERATED FILE: do not edit. Changes here are overwritten."

# How many lines dotyard puts above the content. See write_filled_file.
readonly GENERATED_HEADER_LINES=5

# The new file while it is being filled in, with real values in it. Empty otherwise.
NEW_SECRET_FILE=""

# Deletes what is left of the new file, so that no values stay behind.
# Exit code: 1 when it couldn't, after saying where it is.
remove_new_secret_file() {
  local secret_file="$NEW_SECRET_FILE" file_path
  NEW_SECRET_FILE=""
  # write_filled_file makes the one with .full.
  if [[ -z $secret_file ]] || rm -f "$secret_file" "$secret_file.full"; then
    return 0
  fi
  for file_path in "$secret_file" "$secret_file.full"; do
    if [[ -e $file_path ]]; then
      log error "couldn't delete $(shorten_home_path "$file_path"), which has secrets in it; delete it yourself"
    fi
  done
  return 1
}

# Says whether a file is one that dotyard filled in, and not the user's own. dotyard may
# replace such a file without asking, so a file that somebody changed at the top is the
# user's own.
#   $1: the full path of the file
file_is_filled_in_by_dotyard() {
  local file_path="$1" first_line=""
  [[ ! -L $file_path && -f $file_path && -r $file_path ]] || return 1
  # read fails on a last line without a newline, but still reads it.
  IFS= read -r first_line <"$file_path" || true
  [[ $first_line == "$GENERATED_FILE_LINE" ]]
}

# Says whether a file has something of the header that dotyard puts above real secrets.
# Also when the file is a link, has another name now, or was changed at the top.
#   $1: the full path of the file
file_has_header_of_secret_file() {
  local file_path="$1" line="" line_count=0
  [[ -f $file_path && -r $file_path ]] || return 1
  # The header is 5 lines. The rest is for lines that somebody put above it.
  while [[ $line_count -lt 20 ]] && { IFS= read -r line || [[ -n $line ]]; }; do
    if [[ $line == *"$GENERATED_FILE_LINE"* || $line == *"# Source-SHA256: "* ]]; then
      return 0
    fi
    line_count=$((line_count + 1))
  done <"$file_path"
  return 1
}

# Says whether a file was filled in from this version of its source.
#   $1: the full path of the filled-in file
#   $2: the SHA-256 of the source
filled_file_has_source() {
  local filled_file="$1" source_checksum="$2"
  file_is_filled_in_by_dotyard "$filled_file" || return 1
  head -n "$GENERATED_HEADER_LINES" "$filled_file" | grep -qxF "# Source-SHA256: $source_checksum"
}

# Checks that a file with secrets can and may be written.
#   $1: the tool
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
# Exit code: 1 when it can't, after saying why.
check_secret_file_can_be_written() {
  local tool="$1" destination_path="$HOME/$3" shown_destination="~/$3"
  check_managers_for_file "$2" "$tool: $shown_destination" || return 1
  if is_inside_dotfiles_repo "$(dirname "$destination_path")" && ! is_under_replaced_folder_link "$destination_path"; then
    set_folder_link_problem "$tool" "$destination_path"
    log error "${FOLDER_LINK_PROBLEM:-$tool: $shown_destination is inside the repo; not writing secrets there}"
    return 1
  fi
  if [[ -d $destination_path && ! -L $destination_path ]]; then
    log warn "$tool: $shown_destination is a real folder; left it alone"
    return 1
  fi
}

# Backs up a real file of the user that is in the way, or removes the user's own
# link, after asking, as link does for every other config. A file that dotyard
# filled in, or an old link to the source in the repo, is replaced without asking.
#   $1: the tool
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
# Exit code: 1 when the user's file or link was left alone.
clear_the_way_for_secret_file() {
  local tool="$1" source_path="$2" destination_path="$HOME/$3"
  if [[ -L $destination_path ]]; then
    if ! link_points_to "$destination_path" "$source_path"; then
      clear_away_other_link "$tool" "$3" || return 1
    fi
  elif [[ -f $destination_path ]] && ! file_is_filled_in_by_dotyard "$destination_path"; then
    clear_away_file "$tool" "$3" || return 1
  fi
}

# Writes the filled-in file: a header, then the content. It is written next to
# its place first and then moved. That also replaces an old link, instead of
# writing the secrets to where the link points.
#   $1: the tool
#   $2: the full path of the source
#   $3: the SHA-256 of the source
#   $4: the file with the content
#   $5: the full path to write to
# Exit code: 1 when it failed. What is at the full path is then still the same.
write_filled_file() {
  local tool="$1" source_path="$2" source_checksum="$3" content_file="$4" destination_path="$5"
  # With umask 077 only the user can read the new file, from the start. The ( )
  # keep that to this one file.
  if ! (
    umask 077
    {
      printf '%s\n' "$GENERATED_FILE_LINE" \
        "# Source: $(shorten_home_path "$source_path") (its references are filled in from your password manager)" \
        "# Source-SHA256: $source_checksum" \
        "# Edit the source, then run: dotyard link $tool" \
        "# Generated: $(current_timestamp)" &&
        cat "$content_file"
    } >"$content_file.full"
  ) || ! mv -f "$content_file.full" "$destination_path"; then
    log error "$tool: couldn't write $(shorten_home_path "$destination_path")"
    return 1
  fi
}

# The next steps for the files that setup left alone, one per line. Set by
# setup_leaves_file_waiting. Setup shows them at the end, see ui/setup-password-manager.sh.
STEPS_FOR_WAITING_FILES=""

# Says whether setup leaves a file alone because its summary said that the file waits for
# the password manager. Also when this run has installed the program by now: it has no
# account yet, and the summary didn't say what is in the way of the file.
#   $1: the tool
#   $2: the destination, a path in the home folder
# Exit code: 0 when the file is left alone, after saying so.
# Adds to: STEPS_FOR_WAITING_FILES.
setup_leaves_file_waiting() {
  # Only setup and doctor fix set this, and doctor fix has no files in these lists.
  if [[ $YES_COVERS_ALL_QUESTIONS != true ]] ||
    ! is_line_in_list "~/$2" "$FILES_WAITING_FOR_MANAGER$FILES_WAITING_FOR_PROGRAM"; then
    return 1
  fi
  log warn "$1: ~/$2 isn't filled in yet; see the next steps at the end"
  STEPS_FOR_WAITING_FILES+="$1: fill in ~/$2 with: dotyard link $1"$'\n'
}

# The files in config/ that ask for a secret, one per line, as paths in config/. Set by
# load_files_asking_for_secrets.
FILES_ASKING_FOR_SECRETS=""

# true once FILES_ASKING_FOR_SECRETS is set. add makes it false when the repo has changed.
FILES_ARE_SEARCHED=false

# Searches all of config/ once in a run, and sets FILES_ASKING_FOR_SECRETS. One search for
# each tool takes much longer.
#
# git does the search, because it skips what .gitignore names: a program can keep a large
# cache in its config folder, and that would make link slow. -I skips binary files.
load_files_asking_for_secrets() {
  # Only in {{ }}. A script can have op:// without them for "op read", which gets the secret
  # itself.
  local reference_pattern='[{][{][[:space:]]*(op|secret)://.*[}][}]'
  # -z leaves out git's quotes around special names. The other two undo settings of the user.
  local -a search_options=(-lzIE --no-color --no-full-name -e "$reference_pattern" -- .)
  if [[ $FILES_ARE_SEARCHED == true ]]; then
    return 0
  fi
  FILES_ARE_SEARCHED=true
  # The first one finds what is in the repo, also when .gitignore names it. The second one
  # finds files that aren't added yet. Finding nothing is no mistake.
  FILES_ASKING_FOR_SECRETS="$({
    safe_git -C "$DOTYARD_REPO/config" grep "${search_options[@]}" || true
    safe_git -C "$DOTYARD_REPO/config" grep --no-index --exclude-standard "${search_options[@]}" || true
  } 2>/dev/null </dev/null | tr '\0' '\n' | sort -u)"
}

# What is wrong with secrets in a linked folder, and what to do. Empty when nothing is. Set
# by set_unfilled_secrets_problem.
UNFILLED_SECRETS_PROBLEM=""

# Sets UNFILLED_SECRETS_PROBLEM for one link. Only a file that is linked by itself is filled
# in, so files in a linked folder aren't. The text names the files, and never shows what is
# in them.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
set_unfilled_secrets_problem() {
  local tool="$1" source="$2" destination="$3" file_path first_file="" file_names="" link_key
  UNFILLED_SECRETS_PROBLEM=""
  if [[ ! -d $DOTYARD_REPO/config/$source ]]; then
    return 0
  fi
  load_files_asking_for_secrets
  while IFS= read -r file_path; do
    if [[ $file_path == "$source"/* ]]; then
      first_file="${first_file:-$file_path}"
      file_names+="${file_names:+, }config/$file_path"
    fi
  done <<<"$FILES_ASKING_FOR_SECRETS"
  if [[ -z $first_file ]]; then
    return 0
  fi
  # The reverse of set_source_of_link: what to write in dotyard.conf for this file.
  link_key="../$first_file"
  if [[ $first_file == "$tool"/* ]]; then
    link_key="${first_file#"$tool"/}"
  fi
  UNFILLED_SECRETS_PROBLEM="$tool: secrets aren't filled in, because the whole folder is linked: $file_names. Under [[$tool.link]] in dotyard.conf, put a line for each file you need in place of the whole folder, such as \"$link_key = $(shown_destination_path "$destination")/${first_file#"$source"/}\", then run: dotyard link $tool"
}

# Fills in a config file from the password manager. Does nothing when it was filled in
# from the same source before, so that the manager doesn't have to be unlocked for
# every run. --force does it again, for values that changed in the manager.
#   $1: the tool
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
# Exit code: 1 when the file isn't in place afterwards, or when a temporary file
# with the values couldn't be deleted. 0 when setup has said that the file waits: the rest
# of the tool is then still set up.
create_file_with_secrets() {
  local tool="$1" source_path="$2"
  local destination_path="$HOME/$3" shown_destination="~/$3"
  # For messages: the path from the repo, config/ssh/config.
  local shown_source="${source_path#"$DOTYARD_REPO"/}"
  local source_checksum secret_is_deleted=true
  if [[ ! -f $source_path ]]; then
    log error "$tool: source $shown_source doesn't exist"
    return 1
  fi
  source_checksum="$(calculate_sha256 <"$source_path")"
  if [[ $FORCE != true ]] && filled_file_has_source "$destination_path" "$source_checksum"; then
    log unchanged "$tool: already up to date: $shown_destination (source unchanged; --force fills it in from your password manager again)"
    return 0
  fi
  if setup_leaves_file_waiting "$tool" "$3"; then
    return 0
  fi
  # Before the sign-in, so that a wrong reference never costs a password. The message
  # doesn't have the reference, because it also goes to the system's journal.
  if ! read_file_with_references "$source_path"; then
    log error "$tool: $shown_source: $REFERENCE_PROBLEM; left $shown_destination alone"
    return 1
  fi
  check_secret_file_can_be_written "$tool" "$source_path" "$3" || return 1
  check_secrets_are_allowed "$tool" "$source_path" "$3" || return 1
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    # Through a folder link that a real run has replaced by now, the file in the repo seems
    # to be in the way.
    if ! is_under_replaced_folder_link "$destination_path"; then
      clear_the_way_for_secret_file "$tool" "$source_path" "$3" || return 1
    fi
    log info "dry run, would fill $shown_destination from $shown_source with its secrets (owner-only)"
    return 0
  fi

  sign_in_to_managers_for_file "$source_path"
  if ! replace_secret_file "$tool" "$source_path" "$3" "$source_checksum"; then
    remove_new_secret_file || true
    put_back_what_was_moved || true
    return 1
  fi
  remove_new_secret_file || secret_is_deleted=false
  delete_what_was_moved
  [[ $secret_is_deleted == true ]]
}

# Fills in the new file and puts it in its place. The caller deletes what is left of
# the new file, and puts back or deletes what was in the way.
#   $1: the tool
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
#   $4: the SHA-256 of the source
# Exit code: 1 when the file isn't in place afterwards.
replace_secret_file() {
  local tool="$1" source_path="$2" source_checksum="$4" error_text
  local destination_path="$HOME/$3" shown_destination="~/$3"
  local shown_source="${source_path#"$DOTYARD_REPO"/}"
  undo_replacement_when_stopped
  # mktemp makes a file that only the user can read.
  if ! mkdir -p "$(dirname "$destination_path")" ||
    ! NEW_SECRET_FILE="$(mktemp "$(dirname "$destination_path")/.dotyard-inject.XXXXXX")"; then
    log error "$tool: couldn't make a file in $(shorten_home_path "$(dirname "$destination_path")")"
    return 1
  fi
  log info "$tool: getting the secrets for $shown_destination"
  # Keeps only the errors: stderr goes to the variable, stdout nowhere.
  if ! error_text="$(fill_in_secrets "$source_path" "$NEW_SECRET_FILE" 2>&1 >/dev/null)"; then
    log error "$tool: couldn't get the secrets for $shown_destination (is your password manager unlocked?)"
    # Not in the message above: that also goes to the system's journal, and the reason
    # can have the names of vaults and items.
    printf '%s\n' "$error_text" >&2
    write_to_log_file "DEBUG" "  > $error_text"
    return 1
  fi
  # The manager's program can have made the file again.
  if ! chmod 600 "$NEW_SECRET_FILE"; then
    log error "$tool: couldn't make the new $shown_destination readable only by you"
    return 1
  fi

  # --force, but the values in the manager are still the same. Compared as text,
  # because small systems don't have cmp.
  if filled_file_has_source "$destination_path" "$source_checksum" &&
    [[ $(tail -n "+$((GENERATED_HEADER_LINES + 1))" "$destination_path") == "$(<"$NEW_SECRET_FILE")" ]]; then
    SOMETHING_CHANGED=false
    log unchanged "$tool: already up to date: $shown_destination (filled in from your password manager)"
    return 0
  fi
  # Only now, so that the user's file stays when the new one can't be filled in.
  clear_the_way_for_secret_file "$tool" "$source_path" "$3" || return 1
  if [[ -L $destination_path ]]; then
    log info "$tool: replacing the symlink $shown_destination with the filled-in file"
  fi
  write_filled_file "$tool" "$source_path" "$source_checksum" "$NEW_SECRET_FILE" "$destination_path" || return 1
  log success "$tool: filled $shown_destination from $shown_source (owner-only)"
}
