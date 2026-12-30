# 1Password, through its command line program op. password-manager.sh says what each
# function has to do. one-password-session.sh has sign_in_to_1password and
# run_op.

# A name without the escapes of JSON. Set by set_name_from_json.
NAME_FROM_JSON=""

# Prints the name of 1Password's program.
print_program_for_1password() {
  echo "op"
}

# Prints one value from 1Password, exactly as it is.
#   $1: the vault
#   $2: the item
#   $3: the field, or a section and a field with a / between
# Exit code: 1 when it can't, with op's reason on stderr.
print_secret_from_1password() {
  # </dev/null: the caller can be reading a list, and op must not read from that.
  run_op read --no-newline "op://$1/$2/$3" </dev/null
}

# Turns a name as it is written in JSON into the name itself, and puts that in
# NAME_FROM_JSON.
#   $1: the text between the quotes
set_name_from_json() {
  local remaining_text="$1"
  NAME_FROM_JSON=""
  # In JSON, a backslash says that the next character is special.
  while [[ $remaining_text == *\\* ]]; do
    NAME_FROM_JSON+="${remaining_text%%\\*}"
    remaining_text="${remaining_text#*\\}"
    case "$remaining_text" in
      # op writes these three characters as a number.
      u0026*) NAME_FROM_JSON+="&" && remaining_text="${remaining_text#u0026}" ;;
      u003c*) NAME_FROM_JSON+="<" && remaining_text="${remaining_text#u003c}" ;;
      u003e*) NAME_FROM_JSON+=">" && remaining_text="${remaining_text#u003e}" ;;
      # A tab or a line break. Each key is one line, so it becomes a space.
      [tnr]*) NAME_FROM_JSON+=" " && remaining_text="${remaining_text#?}" ;;
      # A quote or a backslash stands for itself.
      *) NAME_FROM_JSON+="${remaining_text:0:1}" && remaining_text="${remaining_text#?}" ;;
    esac
  done
  NAME_FROM_JSON+="$remaining_text"
}

# Prints the SSH keys in a vault, one per line: the name, a tab, and the public key.
# It only asks for the public key, so op never gives the private one.
#   $1: the vault
# Exit code: 1 when they can't all be read, with the reason on stderr.
list_ssh_keys_in_1password() {
  local item_list line item_id="" key_name="" public_key found_count=0
  # op puts each value on a line of its own. The spaces in front tell the item's own id
  # from the one of its vault, which comes after it.
  local item_id_pattern='^    "id": "([A-Za-z0-9]+)"'
  local title_pattern='^    "title": "(.*)",?$'
  local vault_id_pattern='^      "id": "([A-Za-z0-9]+)"'
  item_list="$(run_op item list --categories "SSH Key" --vault "$1" --format json </dev/null)" || return 1
  while IFS= read -r line; do
    if [[ $line =~ $item_id_pattern ]]; then
      item_id="${BASH_REMATCH[1]}"
    elif [[ $line =~ $title_pattern ]]; then
      set_name_from_json "${BASH_REMATCH[1]}"
      key_name="$NAME_FROM_JSON"
    elif [[ -n $item_id && $line =~ $vault_id_pattern ]]; then
      # With ids, because op doesn't take a name with a / or another special character.
      public_key="$(run_op read "op://${BASH_REMATCH[1]}/$item_id/public key" </dev/null)" || return 1
      printf '%s\t%s\n' "$key_name" "$public_key"
      item_id=""
      found_count=$((found_count + 1))
    fi
  done <<<"$item_list"
  # Never say that there are no keys when the list looks different than expected: the
  # caller would then make a second key with the same name.
  if [[ $found_count -eq 0 && $item_list == *'"id"'* ]]; then
    echo "couldn't understand the list of items from op" >&2
    return 1
  fi
}

# Prints a private SSH key in the form that ssh-add reads.
#   $1: the vault
#   $2: the name of the key
# Exit code: 1 when it can't, with op's reason on stderr.
print_ssh_private_key_from_1password() {
  # With the line break at the end: ssh-add refuses a key without it.
  run_op read "op://$1/$2/private key?ssh-format=openssh" </dev/null
}

# Prints where the ssh-agent of 1Password's app listens. Nothing when the app isn't there
# or its agent is off.
print_ssh_agent_of_1password() {
  local agent_socket
  # Linux, and then macOS. The number is 1Password's own, the same for everybody.
  for agent_socket in "$HOME/.1password/agent.sock" \
    "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"; do
    if [[ -S $agent_socket ]]; then
      printf '%s\n' "$agent_socket"
      return 0
    fi
  done
}

# Prints the names of all items in a vault, one per line.
#   $1: the vault
# Exit code: 1 when they can't be read, with the reason on stderr.
list_items_in_1password() {
  local item_list line found_count=0
  # The four spaces tell the item's own name from what is deeper inside it.
  local title_pattern='^    "title": "(.*)",?$'
  item_list="$(run_op item list --vault "$1" --format json </dev/null)" || return 1
  while IFS= read -r line; do
    if [[ $line =~ $title_pattern ]]; then
      set_name_from_json "${BASH_REMATCH[1]}"
      printf '%s\n' "$NAME_FROM_JSON"
      found_count=$((found_count + 1))
    fi
  done <<<"$item_list"
  # The same as in list_ssh_keys_in_1password: not understood isn't the same as empty.
  if [[ $found_count -eq 0 && $item_list == *'"id"'* ]]; then
    echo "couldn't understand the list of items from op" >&2
    return 1
  fi
}

# Makes a Server item with how to reach a computer. None of the values is a secret.
#   $1: the vault
#   $2: the name
#   $3: the address
#   $4: the user
#   $5: the port
# Exit code: 1 when it can't, with op's reason on stderr.
make_server_in_1password() {
  run_op item create --category Server --vault "$1" --title "$2" \
    "hostname[text]=$3" "username=$4" "port[text]=$5" </dev/null >/dev/null
}

# Makes an Ed25519 key in a vault. 1Password makes it itself.
#   $1: the vault
#   $2: the name
# Exit code: 1 when it can't, with op's reason on stderr.
make_ssh_key_in_1password() {
  # op prints the new item. It leaves out the private key, but nobody needs the rest.
  # </dev/null also because op takes text from a pipe as a description of the item.
  run_op item create --category "SSH Key" --vault "$1" --title "$2" \
    --ssh-generate-key ed25519 </dev/null >/dev/null
}
