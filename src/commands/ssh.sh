# The ssh command: sets up SSH on this computer.
#
#   dotyard ssh            how things are, and the steps that are missing
#   dotyard ssh keys       src/ssh/computer-key.sh
#   dotyard ssh register   src/ssh/register-computer.sh
#   dotyard ssh allow      src/ssh/allow-keys.sh

# What dotyard ssh found out, true or false. Set by show_ssh_overview.
SSH_KEY_IS_THERE=false
SSH_AGENT_HAS_KEY=false
SSH_IS_REGISTERED=false
SSH_KEYS_ARE_CHOSEN=false

# Runs dotyard ssh.
#   $1: keys, register, allow, or nothing for the overview
#   $2 and on: for allow, the keys to allow
# Exit code: 1 when something failed, 2 for wrong arguments.
cmd_ssh() {
  local action="${1:-}"
  if [[ $# -gt 0 ]]; then
    shift
  fi
  check_ssh_arguments "$action" $#
  check_ssh_is_installed || exit 1
  case "$action" in
    keys) set_up_ssh_key || exit 1 ;;
    register) register_computer || exit 1 ;;
    allow) allow_ssh_keys "$@" || exit 1 ;;
    "") show_ssh_and_offer_steps || exit 1 ;;
  esac
}

# Stops the run with exit code 2 for wrong arguments. It doesn't show what was typed: that
# can be a key.
#   $1: the first word after ssh
#   $2: how many words come after that
check_ssh_arguments() {
  case "$1" in
    "" | keys | register | allow) ;;
    *)
      log error "usage: dotyard ssh [keys | register | allow [key...]]"
      exit 2
      ;;
  esac
  if [[ $1 != allow && $2 -gt 0 ]]; then
    log error "dotyard ssh $1 takes no more words"
    exit 2
  fi
  if [[ $1 != register && -n $SSH_IP_FLAG$SSH_USER_FLAG$SSH_PORT_FLAG ]] ||
    [[ $1 != register && $SSH_TAILSCALE_FLAG == true ]]; then
    log error "--ip, --tailscale, --user and --port are for dotyard ssh register"
    exit 2
  fi
  if [[ $SSH_CHANGE_FLAG == true && ($1 != allow || $2 -gt 0) ]]; then
    log error "--change is for dotyard ssh allow, without keys after it"
    exit 2
  fi
}

# Shows how things are and what comes next. On a terminal, goes through the missing steps.
# Exit code: 1 when a step failed.
show_ssh_and_offer_steps() {
  set_computer_name || return 1
  show_ssh_overview || return 1
  if ! show_next_ssh_step; then
    return 0
  fi
  if [[ $DRY_RUN == true ]] || ! has_terminal; then
    return 0
  fi
  offer_ssh_steps
}

# Prints the four lines about SSH on this computer.
# Exit code: 1 when ~/.ssh/authorized_keys can't be read.
show_ssh_overview() {
  local key_text="none yet" agent_text="off" registered_text="no" key_count=0 line
  read_authorized_keys || return 1
  if set_computer_key_file; then
    SSH_KEY_IS_THERE=true
    key_text="$(shorten_home_path "$COMPUTER_KEY_FILE")"
  fi
  if find_ssh_agent; then
    agent_text="on, without this computer's key"
    if [[ $SSH_KEY_IS_THERE == true && -f $COMPUTER_KEY_FILE ]] && ssh_agent_has_key "$COMPUTER_KEY_FILE"; then
      SSH_AGENT_HAS_KEY=true
      agent_text="on, with this computer's key"
    fi
  fi
  if ! dotfiles_repo_is_there; then
    registered_text="no, that needs a dotfiles repo (see: dotyard init --help)"
  else
    set_ssh_config_source
    if ssh_config_has_computer "$COMPUTER_NAME"; then
      SSH_IS_REGISTERED=true
      registered_text="yes, in config/$SSH_CONFIG_SOURCE"
    fi
  fi
  while IFS= read -r line; do
    if [[ -n $line ]]; then
      key_count=$((key_count + 1))
    fi
  done <<<"$DOTYARD_KEY_LINES"
  key_count=$((key_count + OWN_KEY_COUNT))
  # A choice of no keys is a choice too.
  if [[ $key_count -gt 0 || $ALLOWED_KEYS_START_LINE -ne 0 ]]; then
    SSH_KEYS_ARE_CHOSEN=true
  fi
  print_result "SSH on this computer ($COMPUTER_NAME)"
  print_result "  its key         $key_text"
  print_result "  ssh-agent       $agent_text"
  print_result "  registered      $registered_text"
  print_result "  may sign in     $key_count key(s)"
  show_ssh_agent_hint
}

# Prints the first step that is missing.
# Exit code: 1 when nothing is missing.
show_next_ssh_step() {
  if [[ $SSH_AGENT_HAS_KEY != true ]]; then
    print_result "Next: dotyard ssh keys       a key for this computer, ready to use"
  elif [[ $SSH_IS_REGISTERED != true ]] && dotfiles_repo_is_there; then
    print_result "Next: dotyard ssh register   lets your other computers find this one"
  elif [[ $SSH_KEYS_ARE_CHOSEN != true ]]; then
    print_result "Next: dotyard ssh allow      chooses who may sign in to this computer"
  else
    print_result "Everything is set up."
    return 1
  fi
}

# Goes through the missing steps, with one question for each. A step that asks something
# itself before it starts isn't asked about here too.
# Exit code: 1 when a step failed.
offer_ssh_steps() {
  local any_failed=false
  if [[ $SSH_AGENT_HAS_KEY != true ]]; then
    print_on_terminal ""
    # Without a key, making one is the question.
    if [[ $SSH_KEY_IS_THERE != true && $(print_password_manager) == none ]] ||
      ask_yes_or_no "Load this computer's key into the ssh-agent, so that it is ready to use?" yes; then
      set_up_ssh_key || any_failed=true
    fi
  fi
  if [[ $SSH_IS_REGISTERED != true ]] && dotfiles_repo_is_there; then
    print_on_terminal ""
    register_computer || any_failed=true
  fi
  if [[ $SSH_KEYS_ARE_CHOSEN != true ]]; then
    print_on_terminal ""
    if ask_yes_or_no "Choose which other computers may sign in to this one?"; then
      allow_ssh_keys || any_failed=true
    fi
  fi
  [[ $any_failed == false ]]
}
