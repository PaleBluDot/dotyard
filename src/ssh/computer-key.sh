# dotyard ssh keys: makes sure that this computer has an SSH key, and that the ssh-agent
# has it.
#
# Without a password manager that is a key in ~/.ssh, made with ssh-keygen when there is
# none. With one, the private key stays in the manager and goes straight into the agent,
# and only the public key is written to ~/.ssh. dotyard never replaces or deletes a key.

# The names of the keys that ssh tries by itself, the best kind first.
readonly SSH_DEFAULT_KEY_NAMES="id_ed25519 id_ed25519_sk id_ecdsa id_ecdsa_sk id_rsa"

# The full path of the .pub file of this computer's key. Set by set_computer_key_file.
COMPUTER_KEY_FILE=""

# Finds this computer's key, and sets COMPUTER_KEY_FILE. Call set_computer_name first.
# Exit code: 1 when there is none. COMPUTER_KEY_FILE is then empty.
set_computer_key_file() {
  local key_name public_key_file
  COMPUTER_KEY_FILE=""
  if [[ $(print_password_manager) != none ]]; then
    if [[ -f $HOME/.ssh/$COMPUTER_NAME.pub ]]; then
      COMPUTER_KEY_FILE="$HOME/.ssh/$COMPUTER_NAME.pub"
      return 0
    fi
    return 1
  fi
  for key_name in "$COMPUTER_NAME" $SSH_DEFAULT_KEY_NAMES; do
    if [[ -f $HOME/.ssh/$key_name ]]; then
      COMPUTER_KEY_FILE="$HOME/.ssh/$key_name.pub"
      return 0
    fi
  done
  # A key with a name of the user's own. Only with both files: other files in the folder
  # aren't keys.
  for public_key_file in "$HOME"/.ssh/*.pub; do
    if [[ -f $public_key_file && -f ${public_key_file%.pub} ]]; then
      COMPUTER_KEY_FILE="$public_key_file"
      return 0
    fi
  done
  return 1
}

# Runs dotyard ssh keys.
# Exit code: 1 when the agent doesn't have this computer's key afterwards.
set_up_ssh_key() {
  set_computer_name || return 1
  prepare_ssh_folder || return 1
  if [[ $(print_password_manager) == none ]]; then
    set_up_key_in_home || return 1
  else
    set_up_key_from_password_manager || return 1
  fi
  show_ssh_agent_hint
}

# ─── A key in ~/.ssh ─────────────────────────────────────────────────────

# Makes a key when there is none, and loads it into the agent.
# Exit code: 1 when it failed or the user said no.
set_up_key_in_home() {
  local shown_key_file
  if ! set_computer_key_file; then
    make_key_in_home || return 1
    if [[ $DRY_RUN == true ]]; then
      return 0
    fi
  fi
  shown_key_file="$(shorten_home_path "${COMPUTER_KEY_FILE%.pub}")"
  write_missing_public_key || return 1
  turn_on_ssh_agent || return 1
  if [[ -f $COMPUTER_KEY_FILE ]] && ssh_agent_has_key "$COMPUTER_KEY_FILE"; then
    log unchanged "this computer has a key, and the ssh-agent has it: $shown_key_file"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would load $shown_key_file into the ssh-agent"
    return 0
  fi
  check_ssh_agent_is_here || return 1
  load_key_from_home "${COMPUTER_KEY_FILE%.pub}" "$shown_key_file"
}

# Asks to make a new key, and makes it. ssh-keygen asks for the passphrase itself, so
# dotyard never sees it.
# Exit code: 1 when there is no key afterwards.
make_key_in_home() {
  local new_key_file="$HOME/.ssh/id_ed25519"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask to make a new key, ~/.ssh/id_ed25519, and load it into the ssh-agent"
    return 0
  fi
  if ! has_terminal; then
    log error "this computer has no SSH key yet; run dotyard ssh keys on a terminal to make one"
    return 1
  fi
  # Another file with this name, such as only the public key. ssh-keygen would replace it.
  if [[ -e $new_key_file || -L $new_key_file || -e $new_key_file.pub || -L $new_key_file.pub ]]; then
    log error "~/.ssh/id_ed25519 or ~/.ssh/id_ed25519.pub is there already, but isn't a complete key; move it away first"
    return 1
  fi
  print_on_terminal "This computer has no SSH key yet. With a key you sign in to other computers and to"
  print_on_terminal "GitHub without their password. It has two files: the private one stays on this"
  print_on_terminal "computer and is never shared, the public one (.pub) you may give to anybody."
  if ! ask_yes_or_no "Make a key for this computer?" yes; then
    log warn "no key made"
    return 1
  fi
  print_on_terminal "Think of a passphrase: a password for the key itself, for when somebody gets this"
  print_on_terminal "computer's files. You type it twice, and see nothing while you type. Enter = none."
  if ! ssh-keygen -q -t ed25519 -f "$new_key_file" -C "$(id -un)@$COMPUTER_NAME" </dev/tty >/dev/tty 2>&1 ||
    [[ ! -f $new_key_file ]]; then
    log error "no key was made"
    return 1
  fi
  COMPUTER_KEY_FILE="$new_key_file.pub"
  log success "made a key for this computer: ~/.ssh/id_ed25519"
}

# Writes the .pub file of a private key that has none. ssh-keygen asks for the passphrase
# when the key has one.
# Exit code: 1 when it is still missing.
write_missing_public_key() {
  local private_key_file="${COMPUTER_KEY_FILE%.pub}" public_key
  if [[ -f $COMPUTER_KEY_FILE ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would write the missing public key $(shorten_home_path "$COMPUTER_KEY_FILE")"
    return 0
  fi
  # Its question goes to the terminal by itself. Only the public key is printed here.
  if ! public_key="$(SSH_ASKPASS_REQUIRE=never ssh-keygen -y -f "$private_key_file" </dev/null)"; then
    log error "couldn't read the public key of $(shorten_home_path "$private_key_file"); run dotyard ssh keys on a terminal, where you can type its passphrase"
    return 1
  fi
  write_public_key_file "$COMPUTER_KEY_FILE" "$public_key"
}

# Loads a private key from ~/.ssh into the agent. ssh-add asks for the passphrase.
#   $1: the full path of the private key
#   $2: the same path for messages
# Exit code: 1 when the agent doesn't have it afterwards.
load_key_from_home() {
  if has_terminal; then
    if ! ssh-add "$1" </dev/tty >/dev/tty 2>&1; then
      log error "couldn't load $2 into the ssh-agent"
      return 1
    fi
  # Without a terminal this only works for a key without a passphrase.
  elif ! SSH_ASKPASS_REQUIRE=never ssh-add -q "$1" </dev/null >/dev/null 2>&1; then
    log error "couldn't load $2 into the ssh-agent; if it has a passphrase, run dotyard ssh keys on a terminal"
    return 1
  fi
  log success "loaded $2 into the ssh-agent"
}

# Writes a public key to a new file. A file that is there already is never changed.
#   $1: the full path
#   $2: the key
# Exit code: 1 when the file doesn't have this key afterwards.
write_public_key_file() {
  local shown_file new_key_text
  shown_file="$(shorten_home_path "$1")"
  if ! set_public_key_parts "$2"; then
    log error "what should go in $shown_file isn't a public key; nothing written"
    return 1
  fi
  new_key_text="$PUBLIC_KEY_TEXT"
  if [[ -e $1 || -L $1 ]]; then
    if [[ -f $1 ]] && set_public_key_parts "$(<"$1")" && [[ $PUBLIC_KEY_TEXT == "$new_key_text" ]]; then
      return 0
    fi
    log error "$shown_file is there already, with another key; dotyard doesn't replace it. Move it away first"
    return 1
  fi
  # set -C: never write over a file that was made since the check above.
  if ! (set -C && umask 022 && printf '%s\n' "$2" >"$1") 2>/dev/null; then
    log error "couldn't write $shown_file"
    return 1
  fi
  log success "wrote the public key to $shown_file"
}

# ─── A key in the password manager ───────────────────────────────────────

# Prints the vault for SSH keys.
# Exit code: 1 when the setting is empty, after saying what to do.
print_ssh_key_vault() {
  local vault
  vault="$(print_setting ssh_key_vault)"
  if [[ -z $vault ]]; then
    log error "dotyard doesn't know in which vault of $(print_password_manager) your SSH keys are; say it once with: dotyard config set ssh_key_vault <vault>"
    return 1
  fi
  printf '%s\n' "$vault"
}

# Gets this computer's key from the password manager into the agent, and the key that git
# signs with. In the manager, this computer's key has the name of this computer.
# Exit code: 1 when the agent doesn't have them afterwards.
set_up_key_from_password_manager() {
  local vault manager signing_fingerprint public_key_file="$HOME/.ssh/$COMPUTER_NAME.pub"
  manager="$(print_password_manager)"
  vault="$(print_ssh_key_vault)" || return 1
  turn_on_ssh_agent || return 1
  signing_fingerprint="$(print_missing_signing_key)"
  # Before the manager is asked for anything: then a second run needs no password.
  if [[ -f $public_key_file ]] && ssh_agent_has_key "$public_key_file"; then
    log unchanged "this computer has a key, and the ssh-agent has it: $COMPUTER_NAME, from $manager"
    if [[ -z $signing_fingerprint ]]; then
      return 0
    fi
  elif [[ $DRY_RUN == true ]]; then
    log info "dry run, would look for the key $COMPUTER_NAME in the vault $vault of $manager, ask to make it when it isn't there, write its public key to $(shorten_home_path "$public_key_file"), and load it into the ssh-agent"
  else
    load_computer_key_from_manager "$vault" "$manager" "$public_key_file" || return 1
  fi
  if [[ -n $signing_fingerprint ]]; then
    load_signing_key_from_manager "$vault" "$signing_fingerprint" || return 1
  fi
}

# Writes the public key of this computer to ~/.ssh and loads the private one.
#   $1: the vault
#   $2: the manager
#   $3: the full path of the .pub file
# Exit code: 1 when the agent doesn't have the key afterwards.
load_computer_key_from_manager() {
  local vault="$1" manager="$2" public_key_file="$3" public_key
  # Not only in the functions below: a sign-in inside $(...) is forgotten.
  prepare_password_manager_for_ssh || return 1
  make_missing_key_in_manager "$vault" "$manager" || return 1
  public_key="$(print_ssh_public_key "$vault" "$COMPUTER_NAME")" || return 1
  write_public_key_file "$public_key_file" "$public_key" || return 1
  if ssh_agent_has_key "$public_key_file"; then
    log success "the ssh-agent has the key $COMPUTER_NAME"
    return 0
  fi
  if [[ $AGENT_IS_OF_PASSWORD_MANAGER == true ]]; then
    log error "the app of $manager has an ssh-agent of its own, and that one doesn't offer the key $COMPUTER_NAME; let it use the vault $vault, in the app's settings for developers"
    return 1
  fi
  check_ssh_agent_is_here || return 1
  load_ssh_key "$vault" "$COMPUTER_NAME"
}

# Prints the fingerprint of the key that git signs with, when the agent doesn't have it.
# Nothing when git doesn't sign with an SSH key, or when the key is a file on this
# computer: git can use that one without the agent.
print_missing_signing_key() {
  local signing_key fingerprint loaded_keys
  signing_key="$(safe_git config --get user.signingkey 2>/dev/null)" || return 0
  signing_key="${signing_key/#\~/$HOME}"
  if [[ $AGENT_IS_OF_PASSWORD_MANAGER == true || -f ${signing_key%.pub} ]]; then
    return 0
  fi
  fingerprint="$(print_signing_key_fingerprint)"
  loaded_keys="$(ssh-add -l 2>/dev/null)" || true
  if [[ -n $fingerprint && $loaded_keys != *"$fingerprint"* ]]; then
    printf '%s\n' "$fingerprint"
  fi
}

# Loads the key that git signs with, when the vault has it.
#   $1: the vault
#   $2: the fingerprint of the key
# Exit code: 1 when it couldn't be loaded. Not when the vault doesn't have it: this
#   computer's own key works without it.
load_signing_key_from_manager() {
  local ssh_keys key_name public_key
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would load the key that git signs with into the ssh-agent"
    return 0
  fi
  prepare_password_manager_for_ssh || return 1
  if ! ssh_keys="$(list_ssh_keys "$1")"; then
    log error "couldn't read the SSH keys in the vault $1"
    return 1
  fi
  while IFS=$'\t' read -r key_name public_key; do
    if [[ -n $public_key && $(print_key_fingerprint - <<<"$public_key") == "$2" ]]; then
      # The name becomes a part of a reference. The same characters as for a vault.
      if [[ $key_name == *[!A-Za-z0-9\ ._-]* ]]; then
        log warn "the key that git signs with has a name with other characters than letters, numbers, spaces, ., _ and -, so it isn't loaded; give it another name"
        return 0
      fi
      check_ssh_agent_is_here || return 1
      load_ssh_key "$1" "$key_name"
      return
    fi
  done <<<"$ssh_keys"
  log warn "the key that git signs with isn't in the vault $1, so it isn't loaded"
}

# Asks to make this computer's key in the password manager, when it isn't there.
#   $1: the vault
#   $2: the manager
# Exit code: 1 when it isn't there afterwards, or when the vault can't be read.
make_missing_key_in_manager() {
  local ssh_keys key_name
  if ! ssh_keys="$(list_ssh_keys "$1")"; then
    log error "couldn't read the SSH keys in the vault $1 of $2"
    return 1
  fi
  while IFS=$'\t' read -r key_name _; do
    if [[ $key_name == "$COMPUTER_NAME" ]]; then
      return 0
    fi
  done <<<"$ssh_keys"
  if ! has_terminal; then
    log error "there is no SSH key called $COMPUTER_NAME in the vault $1 of $2; run dotyard ssh keys on a terminal to make one"
    return 1
  fi
  print_on_terminal "There is no key for this computer in $2 yet. With a key you sign in to other"
  print_on_terminal "computers and to GitHub without their password. The private part stays in $2."
  if ! ask_yes_or_no "Make a key called $COMPUTER_NAME in the vault $1?" yes; then
    log warn "no key made"
    return 1
  fi
  make_ssh_key "$1" "$COMPUTER_NAME"
}
