# ~/.ssh/authorized_keys: the public keys that may sign in to this computer.
#
# dotyard writes only between its own two lines in that file. Everything outside them is
# the user's and stays as it is, byte for byte. Between them, a key that the user didn't
# allow is a comment, so that dotyard knows that it has asked about it:
#
#   # >>> dotyard ssh allow: dotyard writes this part >>>
#   ssh-ed25519 AAAA... laptop
#   # not allowed: ssh-ed25519 AAAA... old-phone
#   # <<< dotyard ssh allow <<<

readonly AUTHORIZED_KEYS_FILE="$HOME/.ssh/authorized_keys"
readonly ALLOWED_KEYS_START="# >>> dotyard ssh allow: dotyard writes this part >>>"
readonly ALLOWED_KEYS_END="# <<< dotyard ssh allow <<<"
readonly REFUSED_KEY_START="# not allowed: "

# The numbers of those two lines, or 0 when they aren't there. Set by
# read_authorized_keys, like the four below.
ALLOWED_KEYS_START_LINE=0
ALLOWED_KEYS_END_LINE=0

# The lines with a key outside dotyard's part, how many there are, and the lines of
# dotyard's part: with a key, and with a key that isn't allowed (without what is in front
# of it). Each line ends in a line break.
OWN_KEY_LINES=""
OWN_KEY_COUNT=0
DOTYARD_KEY_LINES=""
REFUSED_KEY_LINES=""

# Reads the file, and sets the variables above. A file that isn't there has no keys.
# Exit code: 1 when dotyard can't work with the file, after saying why.
read_authorized_keys() {
  local line line_number=0
  ALLOWED_KEYS_START_LINE=0
  ALLOWED_KEYS_END_LINE=0
  OWN_KEY_LINES=""
  OWN_KEY_COUNT=0
  DOTYARD_KEY_LINES=""
  REFUSED_KEY_LINES=""
  if [[ -L $AUTHORIZED_KEYS_FILE ]]; then
    log error "~/.ssh/authorized_keys is a link to $(readlink "$AUTHORIZED_KEYS_FILE"); dotyard only changes a real file"
    return 1
  fi
  if [[ ! -e $AUTHORIZED_KEYS_FILE ]]; then
    return 0
  fi
  if [[ ! -f $AUTHORIZED_KEYS_FILE || ! -r $AUTHORIZED_KEYS_FILE ]]; then
    log error "~/.ssh/authorized_keys isn't a file that dotyard can read"
    return 1
  fi
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    if [[ $line == "$ALLOWED_KEYS_START" ]]; then
      if [[ $ALLOWED_KEYS_START_LINE -ne 0 ]]; then
        report_damaged_authorized_keys
        return 1
      fi
      ALLOWED_KEYS_START_LINE="$line_number"
    elif [[ $line == "$ALLOWED_KEYS_END" ]]; then
      if [[ $ALLOWED_KEYS_START_LINE -eq 0 || $ALLOWED_KEYS_END_LINE -ne 0 ]]; then
        report_damaged_authorized_keys
        return 1
      fi
      ALLOWED_KEYS_END_LINE="$line_number"
    elif [[ $ALLOWED_KEYS_START_LINE -ne 0 && $ALLOWED_KEYS_END_LINE -eq 0 ]]; then
      if [[ $line == "$REFUSED_KEY_START"* ]]; then
        REFUSED_KEY_LINES+="${line#"$REFUSED_KEY_START"}"$'\n'
      elif [[ -n $line && $line != "#"* ]]; then
        DOTYARD_KEY_LINES+="$line"$'\n'
      fi
    else
      trim_text "$line"
      if [[ -n $TRIMMED_TEXT && $TRIMMED_TEXT != "#"* ]]; then
        OWN_KEY_LINES+="$TRIMMED_TEXT"$'\n'
        OWN_KEY_COUNT=$((OWN_KEY_COUNT + 1))
      fi
    fi
  done <"$AUTHORIZED_KEYS_FILE"
  if [[ $ALLOWED_KEYS_START_LINE -ne 0 && $ALLOWED_KEYS_END_LINE -eq 0 ]]; then
    report_damaged_authorized_keys
    return 1
  fi
}

# Says that the two lines of dotyard aren't there once each. It isn't known then which
# lines are the user's.
report_damaged_authorized_keys() {
  log error "dotyard can't tell which part of ~/.ssh/authorized_keys is its own, so it changes nothing. That part starts with \"$ALLOWED_KEYS_START\" and ends with \"$ALLOWED_KEYS_END\", each once: correct that, or take both lines out"
}

# Says whether a key is on a line of the user's own. It can have options in front of it.
#   $1: the kind and the text of the key
user_line_has_key() {
  local line
  while IFS= read -r line; do
    # The spaces make sure that only the whole key matches.
    if [[ " ${line//$'\t'/ } " == *" $1 "* ]]; then
      return 0
    fi
  done <<<"$OWN_KEY_LINES"
  return 1
}

# Prints the whole new file: the user's lines, with dotyard's part in its old place or at
# the end.
#   $1: the lines for dotyard's part. Each one ends in a line break.
# Exit code: 1 when it failed.
print_new_authorized_keys() {
  if [[ $ALLOWED_KEYS_START_LINE -gt 1 ]]; then
    head -n "$((ALLOWED_KEYS_START_LINE - 1))" "$AUTHORIZED_KEYS_FILE" || return 1
  elif [[ $ALLOWED_KEYS_START_LINE -eq 0 && -s $AUTHORIZED_KEYS_FILE ]]; then
    cat "$AUTHORIZED_KEYS_FILE" || return 1
    # A last line without a line break. Without this, dotyard's line would become a part
    # of the user's last key.
    if [[ -n $(tail -c 1 "$AUTHORIZED_KEYS_FILE") ]]; then
      echo || return 1
    fi
  fi
  printf '%s\n%s%s\n' "$ALLOWED_KEYS_START" "$1" "$ALLOWED_KEYS_END" || return 1
  if [[ $ALLOWED_KEYS_END_LINE -ne 0 ]]; then
    tail -n "+$((ALLOWED_KEYS_END_LINE + 1))" "$AUTHORIZED_KEYS_FILE" || return 1
  fi
}

# Replaces the file, after making a backup. The new file is made next to it and then
# moved over it, so there is always a whole one.
#   $1: the lines for dotyard's part. Each one ends in a line break.
# Exit code: 1 when it failed. The old file is then still there.
write_authorized_keys() {
  local new_file backup_suffix backup_file
  # Again: somebody can have added a key while the user was choosing.
  read_authorized_keys || return 1
  if ! new_file="$(mktemp "$HOME/.ssh/.dotyard-authorized-keys.XXXXXX")"; then
    log error "couldn't make a file in ~/.ssh; nothing changed"
    return 1
  fi
  if ! print_new_authorized_keys "$1" >"$new_file" || ! chmod 600 "$new_file"; then
    rm -f "$new_file"
    log error "couldn't write the new ~/.ssh/authorized_keys; the old one is still there"
    return 1
  fi
  if [[ -f $AUTHORIZED_KEYS_FILE ]]; then
    backup_suffix="$(print_setting backup_suffix)"
    # With the time in it, so that an older backup is never replaced.
    if ! backup_file="$(mktemp "$AUTHORIZED_KEYS_FILE${backup_suffix:-$BACKUP_SUFFIX}-$(date +%Y%m%d-%H%M%S)-XXXXXX")" ||
      ! cat "$AUTHORIZED_KEYS_FILE" >"$backup_file"; then
      rm -f "$new_file"
      log error "couldn't back up ~/.ssh/authorized_keys; nothing changed"
      return 1
    fi
    log info "the old file is kept as $(shorten_home_path "$backup_file")"
  fi
  if ! mv -f "$new_file" "$AUTHORIZED_KEYS_FILE"; then
    rm -f "$new_file"
    log error "couldn't replace ~/.ssh/authorized_keys; the old one is still there"
    return 1
  fi
}
