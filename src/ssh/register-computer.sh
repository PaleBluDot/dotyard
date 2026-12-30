# dotyard ssh register: makes this computer known, so that the user's other computers can
# reach it with "ssh <name>".
#
# It adds a Host block to the SSH config in the dotfiles repo. The address, the user and
# the port are in the block itself, or in the password manager when there is one with a
# vault for servers. Nothing is committed.

# The address of this computer. Set by set_computer_address.
COMPUTER_ADDRESS=""

# The block for the SSH config. Set by set_host_block.
HOST_BLOCK=""

# Runs dotyard ssh register.
# Exit code: 1 when this computer isn't registered afterwards, 2 for a wrong flag.
register_computer() {
  local user port server_vault=""
  user="${SSH_USER_FLAG:-$(id -un)}"
  port="${SSH_PORT_FLAG:-22}"
  check_register_flags "$user" "$port"
  require_dotfiles_repo
  set_computer_name || return 1
  prepare_ssh_folder || return 1
  set_ssh_config_source
  if ssh_config_has_computer "$COMPUTER_NAME"; then
    log unchanged "this computer is registered already, as $COMPUTER_NAME in config/$SSH_CONFIG_SOURCE. To change it, edit that file"
    return 0
  fi
  check_ssh_config_can_be_changed || return 1
  set_computer_address || return 1
  if [[ $(print_password_manager) != none ]]; then
    server_vault="$(print_setting ssh_server_vault)"
  fi
  set_host_block "$user" "$port" "$server_vault"
  confirm_registering "$user" "$port" "$server_vault" || return 1
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  if [[ -n $server_vault ]]; then
    make_server_item "$server_vault" "$COMPUTER_NAME" "$COMPUTER_ADDRESS" "$user" "$port" || return 1
  fi
  write_host_block "$server_vault" || return 1
  log info "next: commit and push that file, and run dotyard update on your other computers. Then \"ssh $COMPUTER_NAME\" works there"
  show_ssh_server_hint
  offer_key_to_github
}

# Stops the run with exit code 2 when a flag of register has a wrong value.
#   $1: the user
#   $2: the port
check_register_flags() {
  if [[ -n $SSH_IP_FLAG && $SSH_TAILSCALE_FLAG == true ]]; then
    log error "use --ip or --tailscale, not both"
    exit 2
  fi
  if [[ -n $SSH_IP_FLAG ]] && ! is_ssh_address "$SSH_IP_FLAG"; then
    log error "--ip needs an address, such as 192.0.2.10, or a name such as box.example.com"
    exit 2
  fi
  if ! is_ssh_user "$1"; then
    log error "the name of the user can have only letters, numbers, ., _ and -; give another one with --user"
    exit 2
  fi
  if ! is_number_up_to "$2" 65535; then
    log error "--port needs a number from 1 to 65535"
    exit 2
  fi
}

# Finds the address where other computers can reach this one, and sets COMPUTER_ADDRESS.
# Exit code: 1 when it can't be found, after saying what to do.
set_computer_address() {
  local network_card
  if [[ -n $SSH_IP_FLAG ]]; then
    COMPUTER_ADDRESS="$SSH_IP_FLAG"
    return 0
  fi
  if [[ $SSH_TAILSCALE_FLAG == true ]]; then
    COMPUTER_ADDRESS="$(tailscale ip -4 2>/dev/null | head -n 1)" || COMPUTER_ADDRESS=""
    if ! is_ssh_address "$COMPUTER_ADDRESS"; then
      log error "this computer has no Tailscale address; is Tailscale installed and on (tailscale up)?"
      return 1
    fi
    return 0
  fi
  # The address that this computer uses to get to the internet. This only asks the system
  # which way it would go: nothing is sent.
  if [[ $DOTYARD_OS == macos ]]; then
    network_card="$(route -n get default 2>/dev/null | awk '/interface:/ { print $2 }')" || network_card=""
    COMPUTER_ADDRESS="$(ipconfig getifaddr "$network_card" 2>/dev/null)" || COMPUTER_ADDRESS=""
  else
    COMPUTER_ADDRESS="$(ip -4 route get 1.1.1.1 2>/dev/null |
      awk '{ for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }')" || COMPUTER_ADDRESS=""
  fi
  if ! is_ssh_address "$COMPUTER_ADDRESS"; then
    log error "couldn't find the address of this computer on your network; give it yourself: dotyard ssh register --ip <address>"
    return 1
  fi
}

# Sets HOST_BLOCK. ssh uses port 22 by itself, so that one isn't in it.
#   $1: the user
#   $2: the port
#   $3: the vault for servers, or nothing to have the values themselves in the block
set_host_block() {
  local address="$COMPUTER_ADDRESS" user="$1" port="$2"
  if [[ -n $3 ]]; then
    address="{{ secret://$3/$COMPUTER_NAME/hostname }}"
    user="{{ secret://$3/$COMPUTER_NAME/username }}"
    port="{{ secret://$3/$COMPUTER_NAME/port }}"
  fi
  HOST_BLOCK="Host $COMPUTER_NAME"$'\n'"    HostName $address"$'\n'"    User $user"
  if [[ $2 != 22 ]]; then
    HOST_BLOCK+=$'\n'"    Port $port"
  fi
}

# Shows what register is going to do, and asks once. A dry run only shows it.
#   $1: the user
#   $2: the port
#   $3: the vault for servers, or nothing
# Exit code: 1 when the user said no, or can't be asked.
confirm_registering() {
  local question="Add these lines?" answer_for_enter=yes manager line
  print_always "With this, your other computers can reach this one with: ssh $COMPUTER_NAME"
  if [[ -n $3 ]]; then
    manager="$(print_password_manager)"
    print_always "An item called $COMPUTER_NAME, in the vault $3 of $manager, gets:"
    print_always "    address $COMPUTER_ADDRESS, user $1, port $2"
  fi
  print_always "These lines go in config/$SSH_CONFIG_SOURCE, in your dotfiles repo:"
  while IFS= read -r line; do
    print_always "    $line"
  done <<<"$HOST_BLOCK"
  if [[ -z $3 ]]; then
    # In a repo that others can read, everybody sees them.
    print_always "Everybody who can read your dotfiles repo sees this address and user name."
    manager="$(print_password_manager)"
    if [[ $manager != none ]]; then
      print_always "To keep them in $manager: answer no, and run dotyard config set ssh_server_vault <vault>"
    fi
    answer_for_enter=no
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: $question"
    return 0
  fi
  if ! has_terminal; then
    log error "dotyard asks before it changes your dotfiles repo; run dotyard ssh register on a terminal"
    return 1
  fi
  if ! ask_yes_or_no "$question" "$answer_for_enter"; then
    log warn "this computer isn't registered; nothing changed"
    return 1
  fi
}

# Puts HOST_BLOCK in the dotfiles repo, and in ~/.ssh/config when dotyard looks after that.
#   $1: the vault for servers, or nothing
# Exit code: 1 when it failed. The SSH config is then as it was, or a message says so.
write_host_block() {
  local config_file size_before=0 is_link=false
  config_file="$(config_source_path "$SSH_CONFIG_SOURCE")"
  if [[ -f $config_file ]]; then
    size_before="$(wc -c <"$config_file")" || return 1
  fi
  if [[ -L $HOME/.ssh/config ]] && link_points_to "$HOME/.ssh/config" "$config_file"; then
    is_link=true
  fi
  add_to_ssh_config "$HOST_BLOCK" || return 1
  if [[ -n $1 ]]; then
    allow_secrets_of_host_block "$1"
  fi

  if [[ $is_link == true && -n $1 ]] || file_is_filled_in_by_dotyard "$HOME/.ssh/config"; then
    # ssh can't read a reference. With a link, ssh would stop working here until the
    # file is filled in, so that is done right away.
    if ! create_file_with_secrets ssh "$config_file" .ssh/config; then
      if [[ $is_link == true && -L $HOME/.ssh/config ]]; then
        undo_add_to_ssh_config "${size_before//[[:space:]]/}" || return 1
        log error "this computer isn't registered: ~/.ssh/config couldn't be filled in, and without that ssh stops working here"
        return 1
      fi
      log warn "~/.ssh/config on this computer doesn't have the new lines yet; run dotyard link ssh"
    fi
  elif [[ $is_link != true ]]; then
    log info "to use that file on this computer too, run: dotyard link ssh"
  fi
  log success "registered this computer as $COMPUTER_NAME in config/$SSH_CONFIG_SOURCE"
}

# Remembers that the references of the block may be filled in. The user just said yes to
# them, so dotyard link doesn't have to ask again.
#   $1: the vault for servers
allow_secrets_of_host_block() {
  local field reference
  load_used_secrets
  NEW_SECRETS=""
  for field in hostname username port; do
    reference="secret://$1/$COMPUTER_NAME/$field"
    if [[ $HOST_BLOCK == *"$reference"* ]] && ! is_line_in_list "$reference -> ~/.ssh/config" "$USED_SECRETS"; then
      NEW_SECRETS+="$reference -> ~/.ssh/config"$'\n'
    fi
  done
  remember_new_secrets
}

# Says what is missing when no other computer can sign in here, because the program that
# lets them in isn't there. dotyard doesn't install or change it.
show_ssh_server_hint() {
  if [[ $DOTYARD_OS == macos ]]; then
    log info "other computers can only sign in when Remote Login is on, in System Settings > General > Sharing"
  elif [[ $DOTYARD_OS == linux && ! -x /usr/sbin/sshd ]] && ! command -v sshd >/dev/null 2>&1; then
    log info "this computer has no SSH server yet, so others can't sign in to it; install the package openssh-server (openssh on Arch)"
  fi
}

# Offers to add this computer's public key to the user's GitHub account, when gh is there
# and logged in. When it doesn't work, the computer is still registered.
offer_key_to_github() {
  if ! command -v gh >/dev/null 2>&1 || ! gh auth token >/dev/null 2>&1; then
    return 0
  fi
  if ! set_computer_key_file || [[ ! -f $COMPUTER_KEY_FILE ]]; then
    return 0
  fi
  if ! ask_yes_or_no "Also add this computer's public key to your GitHub account, so that git can sign in there with it?"; then
    return 0
  fi
  if run_cmd safe_gh ssh-key add "$COMPUTER_KEY_FILE" --title "$COMPUTER_NAME" --type authentication; then
    log success "GitHub has the public key of this computer"
  else
    log warn "GitHub didn't take the key. gh may need permission first: gh auth refresh -h github.com -s admin:public_key. Then run: gh ssh-key add $(shorten_home_path "$COMPUTER_KEY_FILE")"
  fi
}
