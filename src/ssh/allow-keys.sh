# dotyard ssh allow: chooses which public keys may sign in to this computer.
#
# The keys to choose from are the ones in the password manager, or the .pub files in
# ~/.ssh without one, and the ones that were chosen before. The user can also name a file
# or give the line of a key. authorized-keys-file.sh reads and writes the file.

# The keys to choose from. The same place in each list is the same key.
ALLOW_KEY_TEXTS=()      # the kind and the text of the key
ALLOW_KEY_NAMES=()      # whose key it is
ALLOW_KEY_IS_ON=()      # true when it may sign in
ALLOW_KEY_WAS_ON=()     # the same, before this run

# true when there is a key that the user hasn't said yes or no to yet.
THERE_ARE_NEW_KEYS=false

# The names of the keys that are on a line of the user's own, with commas between.
KEYS_ON_USER_LINES=""

# Runs dotyard ssh allow.
#   $@: keys to allow: the line of a public key, a file with public keys, or the name of a
#       key. Without any, the user picks from a list.
# Exit code: 1 when it failed or the user left.
allow_ssh_keys() {
  prepare_ssh_folder || return 1
  read_authorized_keys || return 1
  add_known_keys || return 1
  if [[ $# -gt 0 ]]; then
    allow_given_keys "$@" || return 1
  else
    add_keys_to_choose_from || return 1
    if ! user_has_to_choose; then
      return 0
    fi
    choose_allowed_keys || return 1
    # Nothing was chosen, so there is nothing to say about saving it.
    if [[ $DRY_RUN == true ]]; then
      return 0
    fi
  fi
  save_allowed_keys
}

# ─── The list of keys ────────────────────────────────────────────────────

# Adds one key to the list, unless it is there already. PUBLIC_KEY_TEXT has the key.
#   $1: its name. Without one, the end of the key is shown.
#   $2: true when it may sign in now
# Sets: ADDED_KEY_INDEX, the place of the key in the list.
add_allow_key() {
  local index name="${1:-}"
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    if [[ ${ALLOW_KEY_TEXTS[index]} == "$PUBLIC_KEY_TEXT" ]]; then
      ADDED_KEY_INDEX="$index"
      return 0
    fi
  done
  set_text_without_control_characters "$name"
  name="$TEXT_WITHOUT_CONTROL_CHARACTERS"
  ADDED_KEY_INDEX="${#ALLOW_KEY_TEXTS[@]}"
  ALLOW_KEY_TEXTS+=("$PUBLIC_KEY_TEXT")
  ALLOW_KEY_NAMES+=("${name:-key without a name}")
  ALLOW_KEY_IS_ON+=("$2")
  ALLOW_KEY_WAS_ON+=("$2")
}

# The place of the last key that add_allow_key was asked for.
ADDED_KEY_INDEX=0

# Adds the keys that the user chose before, and the ones they didn't want.
# Exit code: 1 when dotyard's part has a line that dotyard didn't write. Saving would
#   lose it.
add_known_keys() {
  local line
  while IFS= read -r line; do
    if [[ -z $line ]]; then
      continue
    fi
    if ! set_public_key_parts "$line"; then
      log error "dotyard's part of ~/.ssh/authorized_keys has a line that dotyard didn't write; move your own lines out of it, below the line \"$ALLOWED_KEYS_END\""
      return 1
    fi
    add_allow_key "$PUBLIC_KEY_NAME" true
  done <<<"$DOTYARD_KEY_LINES"
  while IFS= read -r line; do
    if set_public_key_parts "$line"; then
      add_allow_key "$PUBLIC_KEY_NAME" false
    fi
  done <<<"$REFUSED_KEY_LINES"
}

# Adds a key that can be chosen. One on a line of the user's own isn't in the list:
# dotyard can't take it away.
#   $1: the line of the key
#   $2: its name
add_key_to_choose_from() {
  local count_before="${#ALLOW_KEY_TEXTS[@]}"
  if ! set_public_key_parts "$1"; then
    log warn "$2 isn't a public key that dotyard can use; left out"
    return 0
  fi
  if user_line_has_key "$PUBLIC_KEY_TEXT"; then
    KEYS_ON_USER_LINES+="${KEYS_ON_USER_LINES:+, }$2"
    return 0
  fi
  add_allow_key "$2" false
  if [[ ${#ALLOW_KEY_TEXTS[@]} -gt $count_before ]]; then
    THERE_ARE_NEW_KEYS=true
  fi
}

# Adds the keys of the password manager, or the .pub files in ~/.ssh without one.
# Exit code: 1 when they can't be read, after saying why.
add_keys_to_choose_from() {
  local vault ssh_keys key_name public_key public_key_file
  if [[ $(print_password_manager) == none ]]; then
    for public_key_file in "$HOME"/.ssh/*.pub; do
      if [[ -f $public_key_file && -r $public_key_file ]]; then
        key_name="${public_key_file##*/}"
        public_key="$(<"$public_key_file")"
        # The name after the key says more than a file name such as id_ed25519.
        if set_public_key_parts "$public_key" && [[ -n $PUBLIC_KEY_NAME ]]; then
          key_name="$PUBLIC_KEY_NAME"
        fi
        add_key_to_choose_from "$public_key" "$key_name"
      fi
    done
    return 0
  fi
  vault="$(print_ssh_key_vault)" || return 1
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would also get the names of the keys in the vault $vault of $(print_password_manager)"
    return 0
  fi
  prepare_password_manager_for_ssh || return 1
  if ! ssh_keys="$(list_ssh_keys "$vault")"; then
    log error "couldn't read the SSH keys in the vault $vault"
    return 1
  fi
  while IFS=$'\t' read -r key_name public_key; do
    if [[ -n $public_key ]]; then
      add_key_to_choose_from "$public_key" "$key_name"
    fi
  done <<<"$ssh_keys"
}

# ─── Keys that the user names ────────────────────────────────────────────

# Allows the keys on the command line, next to the ones that are allowed already. It
# never shows what was typed: that can be a private key by mistake.
#   $@: the keys, files or names
# Exit code: 1 when one of them isn't a public key. Nothing is changed then.
allow_given_keys() {
  local given_key index found names_are_read=false argument_number=0
  for given_key in "$@"; do
    argument_number=$((argument_number + 1))
    if set_public_key_parts "$given_key"; then
      allow_given_line "$given_key"
      continue
    fi
    expand_home_folder "$given_key"
    if [[ -f $FULL_PATH ]]; then
      allow_keys_in_file "$FULL_PATH" || return 1
      continue
    fi
    if [[ $names_are_read == false ]]; then
      names_are_read=true
      add_keys_to_choose_from || return 1
      if [[ $DRY_RUN == true && $(print_password_manager) != none ]]; then
        log info "dry run, would allow the key with the name that you gave, when it is there"
        return 0
      fi
    fi
    found=false
    for ((index = 0; index < ${#ALLOW_KEY_NAMES[@]}; index++)); do
      if [[ ${ALLOW_KEY_NAMES[index]} == "$given_key" ]]; then
        ALLOW_KEY_IS_ON[index]=true
        found=true
      fi
    done
    if [[ $found == false && ", $KEYS_ON_USER_LINES, " != *", $given_key, "* ]]; then
      log error "number $argument_number of what you gave isn't the line of a public key, a file, or the name of a key; nothing changed. A line has quotes around it: dotyard ssh allow \"ssh-ed25519 AAAA... laptop\""
      return 1
    fi
  done
}

# Allows the key of one line.
#   $1: the line. set_public_key_parts has said that it is right.
allow_given_line() {
  set_public_key_parts "$1" || return 1
  if user_line_has_key "$PUBLIC_KEY_TEXT"; then
    KEYS_ON_USER_LINES+="${KEYS_ON_USER_LINES:+, }${PUBLIC_KEY_NAME:-key without a name}"
    return 0
  fi
  add_allow_key "$PUBLIC_KEY_NAME" false
  ALLOW_KEY_IS_ON[ADDED_KEY_INDEX]=true
}

# Allows every key in a file.
#   $1: the full path
# Exit code: 1 when there is something else in it, or no key at all.
allow_keys_in_file() {
  local line shown_file key_count=0
  shown_file="$(shorten_home_path "$1")"
  if [[ ! -r $1 ]]; then
    log error "$shown_file can't be read; nothing changed"
    return 1
  fi
  while IFS= read -r line || [[ -n $line ]]; do
    trim_text "$line"
    if [[ -z $TRIMMED_TEXT || $TRIMMED_TEXT == "#"* ]]; then
      continue
    fi
    if ! set_public_key_parts "$TRIMMED_TEXT"; then
      log error "$shown_file has something else in it than public keys; nothing changed. The file with the public key ends in .pub"
      return 1
    fi
    allow_given_line "$TRIMMED_TEXT"
    key_count=$((key_count + 1))
  done <"$1"
  if [[ $key_count -eq 0 ]]; then
    log error "there is no public key in $shown_file; nothing changed"
    return 1
  fi
}

# ─── Choosing from the list ──────────────────────────────────────────────

# Says whether the user has to see the list. Otherwise says how things are.
# Exit code: 1 when there is nothing to choose, or nothing new.
user_has_to_choose() {
  if [[ ${#ALLOW_KEY_TEXTS[@]} -eq 0 ]]; then
    show_keys_on_user_lines
    if [[ $DRY_RUN == true && $(print_password_manager) != none ]]; then
      return 1
    fi
    log info "there are no other keys to choose from. To let another computer in: run dotyard ssh keys on that one, and copy the line in its .pub file. Then run here, with the quotes: dotyard ssh allow \"ssh-ed25519 AAAA... laptop\""
    return 1
  fi
  if [[ $THERE_ARE_NEW_KEYS != true && $SSH_CHANGE_FLAG != true ]]; then
    show_keys_on_user_lines
    log unchanged "may sign in to this computer: $(print_allowed_key_names). There are no new keys; to choose again: dotyard ssh allow --change"
    return 1
  fi
}

# Prints the names of the keys that are on, with commas between.
print_allowed_key_names() {
  local index names=""
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
      names+="${names:+, }${ALLOW_KEY_NAMES[index]}"
    fi
  done
  echo "${names:-no key}"
}

# Names the keys that dotyard leaves alone.
show_keys_on_user_lines() {
  if [[ -n $KEYS_ON_USER_LINES ]]; then
    log info "already allowed by a line of your own in ~/.ssh/authorized_keys, which dotyard leaves alone: $KEYS_ON_USER_LINES"
  fi
}

# Lets the user choose, and sets ALLOW_KEY_IS_ON.
# Exit code: 1 when the user left or can't be asked.
choose_allowed_keys() {
  local index names=""
  show_keys_on_user_lines
  if [[ $DRY_RUN == true ]]; then
    for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
      names+="${names:+, }${ALLOW_KEY_NAMES[index]}"
    done
    log info "dry run, would let you choose which of these keys may sign in: $names"
    return 0
  fi
  if ! has_terminal; then
    log error "dotyard needs a terminal to let you choose; or name what to allow: dotyard ssh allow <name, file or line of a public key>"
    return 1
  fi
  print_on_terminal "Whoever has one of the keys that you switch on can sign in to this computer as you."
  if ! show_list choose_allowed_keys_with_gum choose_allowed_keys_by_number; then
    log warn "left without a choice; nothing changed"
    return 1
  fi
}

# Prints the row of a key: its number, its name and its fingerprint. The number makes
# each row different.
#   $1: its place in the list
print_allow_key_row() {
  # gum has commas between the rows that are switched on.
  printf '%2d  %-20s %s' "$(($1 + 1))" "${ALLOW_KEY_NAMES[$1]//,/ }" \
    "$(print_key_fingerprint - <<<"${ALLOW_KEY_TEXTS[$1]}")"
}

# The list with gum.
# Exit code: gum's.
choose_allowed_keys_with_gum() {
  local index picked_rows rows_on=""
  local -a rows=()
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    rows+=("$(print_allow_key_row "$index")")
    if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
      rows_on+="${rows_on:+,}${rows[index]}"
    fi
  done
  picked_rows="$(pick_many_with_gum "Who may sign in here?" "$rows_on" "${rows[@]}")" || return $?
  for ((index = 0; index < ${#rows[@]}; index++)); do
    ALLOW_KEY_IS_ON[index]=false
    if is_line_in_list "${rows[index]}" "$picked_rows"; then
      ALLOW_KEY_IS_ON[index]=true
    fi
  done
}

# The list without gum. Shows it again after every answer, until the user only presses
# Enter.
# Exit code: 1 when the user wants to leave.
choose_allowed_keys_by_number() {
  local index number mark
  while true; do
    print_on_terminal "Who may sign in here? ([x] = yes)"
    for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
      mark=" "
      if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
        mark="x"
      fi
      print_on_terminal "  [$mark] $(print_allow_key_row "$index")"
    done
    ask_for_answer "Enter = done, q = leave, or numbers to switch on/off: "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      return 0
    fi
    if read_picked_numbers "$TYPED_ANSWER" "${#ALLOW_KEY_TEXTS[@]}"; then
      for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
        index=$((number - 1))
        if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
          ALLOW_KEY_IS_ON[index]=false
        else
          ALLOW_KEY_IS_ON[index]=true
        fi
      done
    fi
  done
}

# ─── Saving ──────────────────────────────────────────────────────────────

# Writes the choice, and says what changed.
# Exit code: 1 when it failed or the user said no. Nothing is changed then.
save_allowed_keys() {
  local index key_line key_lines="" old_key_lines="" on_count=0 was_on_count=0
  # First the ones that are on, then the others as comments. Both in the order of the
  # list, so that the same choice gives the same text.
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    if [[ ${ALLOW_KEY_WAS_ON[index]} == true ]]; then
      was_on_count=$((was_on_count + 1))
    fi
    if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
      on_count=$((on_count + 1))
      key_lines+="${ALLOW_KEY_TEXTS[index]} ${ALLOW_KEY_NAMES[index]}"$'\n'
    fi
  done
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    if [[ ${ALLOW_KEY_IS_ON[index]} != true ]]; then
      key_lines+="$REFUSED_KEY_START${ALLOW_KEY_TEXTS[index]} ${ALLOW_KEY_NAMES[index]}"$'\n'
    fi
  done
  # What is there now, in the same form.
  old_key_lines="$DOTYARD_KEY_LINES"
  while IFS= read -r key_line; do
    if [[ -n $key_line ]]; then
      old_key_lines+="$REFUSED_KEY_START$key_line"$'\n'
    fi
  done <<<"$REFUSED_KEY_LINES"
  if [[ $key_lines == "$old_key_lines" ]]; then
    show_keys_on_user_lines
    log unchanged "nothing to change in ~/.ssh/authorized_keys"
    return 0
  fi

  if [[ $((on_count + OWN_KEY_COUNT)) -eq 0 && $((was_on_count + OWN_KEY_COUNT)) -gt 0 ]]; then
    confirm_no_keys_left || return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    write_authorized_keys "$key_lines" || return 1
  fi
  show_changed_keys
}

# Asks before the last key goes: the user can be on another computer now.
# Exit code: 1 when the user said no, or can't be asked.
confirm_no_keys_left() {
  local question="After this no key may sign in to this computer. If you can only reach it with SSH, you lock yourself out. Go on?"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: $question"
    return 0
  fi
  if ! ask_yes_or_no "$question"; then
    log warn "nothing changed"
    return 1
  fi
}

# Says for each key whether it was added or taken away.
show_changed_keys() {
  local index name can="can" cannot="can't"
  if [[ $DRY_RUN == true ]]; then
    can="would be able to"
    cannot="wouldn't be able to"
  fi
  for ((index = 0; index < ${#ALLOW_KEY_TEXTS[@]}; index++)); do
    name="${ALLOW_KEY_NAMES[index]}"
    if [[ ${ALLOW_KEY_IS_ON[index]} == "${ALLOW_KEY_WAS_ON[index]}" ]]; then
      continue
    fi
    if [[ ${ALLOW_KEY_IS_ON[index]} == true ]]; then
      log success "$name $can sign in to this computer"
    else
      log success "$name $cannot sign in to this computer any more"
    fi
  done
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, ~/.ssh/authorized_keys stays as it is"
  else
    log success "saved your choice in ~/.ssh/authorized_keys"
  fi
}
