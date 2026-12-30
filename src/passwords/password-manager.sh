# The password manager of this machine. The rest of dotyard only calls the functions
# in this file and in fill-in-secrets.sh, and never a manager itself.
#
# No manager is the default, and nothing in dotyard needs one. The setting
# password_manager in dotyard.conf chooses one.
#
# To add a manager:
#   1. Add one word to PASSWORD_MANAGERS in src/config/sections/settings.sh, such as
#      bitwarden. That is also the value of the setting. It can have only letters,
#      numbers and _ in it, because it is a part of the names below.
#   2. Write src/passwords/<word>.sh and add it to src/modules.list. It has these
#      functions, with the word at the end:
#        print_program_for_<word>
#            Prints the name of its command line program.
#        sign_in_to_<word>
#            Signs in when that is needed. Asks for a password at most once in a run,
#            and only on a terminal. Leaves nothing behind after the run, unless the
#            setting keep_password_session is true. What it needs to stay signed in may
#            not be in the environment: hooks and package managers get that.
#            Exit code: 1 when it isn't signed in afterwards.
#        print_secret_from_<word> <vault> <item> <field>
#            Prints one value exactly as it is, without a line break after it.
#            Exit code: 1 when it can't, with the reason on stderr.
#        list_ssh_keys_in_<word> <vault>
#            Prints a line for each SSH key: the name, a tab, and the public key.
#            Exit code: 1 when it can't read them all, with the reason on stderr.
#        make_ssh_key_in_<word> <vault> <name>
#            Makes a new Ed25519 key inside the manager, and prints nothing.
#            Exit code: 1 when it can't, with the reason on stderr.
#        print_ssh_private_key_from_<word> <vault> <name>
#            Prints one private key in OpenSSH's own form, with a line break at the end.
#            Only load_ssh_key calls it, and sends it straight to ssh-add.
#            Exit code: 1 when it can't, with the reason on stderr.
#        print_ssh_agent_of_<word>
#            Prints where the ssh-agent of the manager's own app listens. Nothing when it
#            has none or it is off. dotyard loads no keys when there is one.
#        list_items_in_<word> <vault>
#            Prints the names of all items in the vault, one per line.
#            Exit code: 1 when it can't read them all, with the reason on stderr.
#        make_server_in_<word> <vault> <name> <address> <user> <port>
#            Makes an item with the fields hostname, username and port, and prints
#            nothing. print_secret_from_<word> has to find them by those names.
#            Exit code: 1 when it can't, with the reason on stderr.
#      A manager that can't hold SSH keys or servers returns 1 in the ones that need
#      them, after saying so. Its print_ssh_agent_of_<word> then prints nothing.
#   3. Name it in the two texts for the user that name the managers: the text for a new
#      dotyard.conf in src/config/write-machine-config.sh, and docs/passwords.md.
#
# A secret may never be an argument of a program: everybody on the machine can see
# those. It may not go to log either, and a private key never goes to a file.

# Prints the manager that dotyard.conf chooses: a word, or none.
print_password_manager() {
  local manager
  manager="$(print_setting password_manager)"
  echo "${manager:-none}"
}

# Checks that a manager is chosen. A word that dotyard doesn't know is a mistake in
# dotyard.conf, which has stopped the run already.
#   $1: what needs it, for the message
# Exit code: 1 when it hasn't, after saying which setting to change.
check_password_manager_is_chosen() {
  if [[ $(print_password_manager) == none ]]; then
    log error "$1 needs a password manager, and none is chosen; set password_manager under [[settings]] in dotyard.conf to one of: $PASSWORD_MANAGERS"
    return 1
  fi
}

# Checks that the program of a manager is installed.
#   $1: the manager
#   $2: what needs it, for the message
# Exit code: 1 when it isn't, after saying so.
check_password_program_is_installed() {
  local program_name
  program_name="$("print_program_for_$1")"
  if ! command -v "$program_name" >/dev/null 2>&1; then
    log warn "$2 needs $program_name, the command line program of $1, which isn't installed; skipped"
    return 1
  fi
}

# Signs in to a manager, when that is needed.
#   $1: the manager
# Exit code: 1 when it isn't signed in afterwards.
sign_in_to_password_manager() {
  "sign_in_to_$1"
}

# Prints one secret exactly as it is. Send the output straight to a file that only the
# user can read, or to the program that needs it.
#   $1: the manager
#   $2: the vault
#   $3: the item
#   $4: the field
# Exit code: 1 when it can't, with the reason on stderr.
print_secret() {
  "print_secret_from_$1" "$2" "$3" "$4"
}

# Makes the manager of this machine ready for a question about SSH keys.
# Exit code: 1 when it can't be used, after saying why.
prepare_password_manager_for_ssh() {
  local manager
  check_password_manager_is_chosen "keeping SSH keys in a password manager" || return 1
  manager="$(print_password_manager)"
  check_password_program_is_installed "$manager" "keeping SSH keys in $manager" || return 1
  # Its messages go to stderr, because list_ssh_keys prints keys on stdout.
  if ! sign_in_to_password_manager "$manager" >&2; then
    log error "couldn't sign in to $manager"
    return 1
  fi
}

# Prints the SSH keys in the manager of this machine, one per line: the name, a tab,
# and the public key. Never a private key.
#   $1: the vault
# Exit code: 1 when they can't all be read. That is not the same as no keys.
list_ssh_keys() {
  local manager
  prepare_password_manager_for_ssh || return 1
  manager="$(print_password_manager)"
  "list_ssh_keys_in_$manager" "$1"
}

# Prints the public key of one SSH key in the manager of this machine.
#   $1: the vault
#   $2: the name of the key
# Exit code: 1 when it can't be read, or when there isn't exactly one with that name.
print_ssh_public_key() {
  local ssh_keys key_name public_key found_key="" found_count=0
  # Here and not only in list_ssh_keys: what happens inside $(...) is forgotten, also a
  # sign-in.
  prepare_password_manager_for_ssh || return 1
  ssh_keys="$(list_ssh_keys "$1")" || return 1
  while IFS=$'\t' read -r key_name public_key; do
    if [[ $key_name == "$2" ]]; then
      found_key="$public_key"
      found_count=$((found_count + 1))
    fi
  done <<<"$ssh_keys"
  if [[ $found_count -ne 1 ]]; then
    log error "expected one SSH key called $2 in the vault $1, but there are $found_count"
    return 1
  fi
  printf '%s\n' "$found_key"
}

# Makes a new Ed25519 key in the manager of this machine. The private key stays there.
# Prints no key: print_ssh_public_key does that.
#   $1: the vault
#   $2: the name for the key
# Exit code: 1 when it wasn't made, also when there is a key with that name already.
make_ssh_key() {
  local vault="$1" new_name="$2" manager ssh_keys key_name
  # Before anything asks for a password: a dry run only says what would happen.
  if [[ $DRY_RUN == true ]]; then
    SOMETHING_CHANGED=true
    log info "dry run, would make the SSH key $new_name in the vault $vault"
    return 0
  fi
  # Not only in list_ssh_keys: a sign-in inside $(...) is forgotten.
  prepare_password_manager_for_ssh || return 1
  # When the keys can't be read, stop: it isn't known then whether this one exists.
  ssh_keys="$(list_ssh_keys "$vault")" || return 1
  while IFS=$'\t' read -r key_name _; do
    if [[ $key_name == "$new_name" ]]; then
      log error "there is already an SSH key called $new_name in the vault $vault; no new one made"
      return 1
    fi
  done <<<"$ssh_keys"
  manager="$(print_password_manager)"
  if ! "make_ssh_key_in_$manager" "$vault" "$new_name"; then
    log error "couldn't make the SSH key $new_name in $manager"
    return 1
  fi
  SOMETHING_CHANGED=true
  log success "made the SSH key $new_name in $manager"
}

# Loads a private key from the manager of this machine into the ssh-agent. It goes from
# one program straight into the other: never to a file, an argument or a variable.
#   $1: the vault
#   $2: the name of the key
# Exit code: 1 when the agent doesn't have it afterwards, after saying so.
load_ssh_key() {
  local vault="$1" key_name="$2" manager error_text
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would load the SSH key $key_name into the ssh-agent"
    return 0
  fi
  prepare_password_manager_for_ssh || return 1
  manager="$(print_password_manager)"
  # Keeps only what the two programs say on stderr. The key is on stdout, which goes to
  # ssh-add.
  if ! error_text="$({ "print_ssh_private_key_from_$manager" "$vault" "$key_name" | ssh-add -q - >/dev/null; } 2>&1)"; then
    log error "couldn't load the SSH key $key_name from $manager into the ssh-agent"
    # Not in the message above: that also goes to the system's journal.
    show_file_names "$error_text"
    return 1
  fi
  log success "loaded the SSH key $key_name from $manager into the ssh-agent"
}

# Prints where the ssh-agent of the manager's own app listens. Nothing when there is none.
print_ssh_agent_of_password_manager() {
  local manager
  manager="$(print_password_manager)"
  if [[ $manager != none ]]; then
    "print_ssh_agent_of_$manager"
  fi
}

# Puts how to reach a computer in an item of the manager of this machine. An item with
# the name that is there already stays as it is.
#   $1: the vault
#   $2: the name of the computer
#   $3: the address
#   $4: the user
#   $5: the port
# Exit code: 1 when the item isn't there afterwards, after saying so.
make_server_item() {
  local vault="$1" name="$2" manager item_names
  prepare_password_manager_for_ssh || return 1
  manager="$(print_password_manager)"
  # When the items can't be read, stop: it isn't known then whether this one exists.
  if ! item_names="$("list_items_in_$manager" "$vault")"; then
    log error "couldn't read the items in the vault $vault of $manager"
    return 1
  fi
  if is_line_in_list "$name" "$item_names"; then
    log warn "$manager has an item called $name already, so that one is used and left as it is; check its fields hostname, username and port"
    return 0
  fi
  if ! "make_server_in_$manager" "$@"; then
    log error "couldn't make the item $name in $manager"
    return 1
  fi
  log success "made the item $name in $manager"
}
