# Finds the ssh-agent, turns it on, and says which keys it has.
#
# The ssh-agent is a program that keeps private keys in memory, so that the user types a
# passphrase once and not for every connection. The variable SSH_AUTH_SOCK says where it
# listens.

# true when the app of the password manager has an agent of its own, and dotyard uses it.
# dotyard then loads nothing. Set by find_ssh_agent.
AGENT_IS_OF_PASSWORD_MANAGER=false

# Where the agent listens when it is on but the user's shell doesn't know it. Empty when
# the shell does. Set by find_ssh_agent.
AGENT_UNKNOWN_TO_SHELL=""

# Says whether there is an agent at SSH_AUTH_SOCK.
ssh_agent_answers() {
  local exit_code=0
  # 0: it has keys. 1: it has none. 2: there is no agent.
  ssh-add -l >/dev/null 2>&1 || exit_code=$?
  [[ $exit_code -ne 2 ]]
}

# Says whether this Linux has an ssh-agent that systemd can start for the user.
system_has_ssh_agent() {
  [[ $DOTYARD_OS == linux ]] && command -v systemctl >/dev/null 2>&1 &&
    systemctl --user cat ssh-agent.socket >/dev/null 2>&1
}

# Prints where that agent listens. Nothing when there is none. It isn't the same place on
# every Linux, so systemd is asked.
print_system_agent_socket() {
  local listen_text
  system_has_ssh_agent || return 0
  # Such as: /run/user/1000/ssh-agent.socket (Stream)
  listen_text="$(systemctl --user show --property=Listen --value ssh-agent.socket 2>/dev/null)" || return 0
  printf '%s\n' "${listen_text%% (*}"
}

# Finds the agent, and sets SSH_AUTH_SOCK for this run when that is needed.
# Exit code: 1 when no agent is on.
find_ssh_agent() {
  local agent_socket
  AGENT_IS_OF_PASSWORD_MANAGER=false
  AGENT_UNKNOWN_TO_SHELL=""
  agent_socket="$(print_ssh_agent_of_password_manager)"
  if [[ -n $agent_socket ]]; then
    export SSH_AUTH_SOCK="$agent_socket"
    AGENT_IS_OF_PASSWORD_MANAGER=true
    return 0
  fi
  if ssh_agent_answers; then
    return 0
  fi
  agent_socket="$(print_system_agent_socket)"
  if [[ -S $agent_socket ]] && SSH_AUTH_SOCK="$agent_socket" ssh_agent_answers; then
    export SSH_AUTH_SOCK="$agent_socket"
    AGENT_UNKNOWN_TO_SHELL="$agent_socket"
    return 0
  fi
  return 1
}

# Makes sure that an agent is on. Asks before turning on the one of the system, which is a
# setting of the user and not of the whole computer.
# Exit code: 1 when no agent is on afterwards, after saying what to do.
turn_on_ssh_agent() {
  if find_ssh_agent; then
    return 0
  fi
  if ! system_has_ssh_agent; then
    log error "no ssh-agent is on: the program that keeps your key ready. Start one with: eval \"\$(ssh-agent)\", and then run dotyard ssh keys again"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask to turn on the ssh-agent, the program that keeps your key ready"
    return 0
  fi
  if ! has_terminal; then
    log error "the ssh-agent is off; turn it on with: systemctl --user enable --now ssh-agent.socket, or run dotyard ssh keys on a terminal"
    return 1
  fi
  print_on_terminal "The ssh-agent is off. It keeps your key ready, so that you don't have to type a passphrase each time."
  if ! ask_yes_or_no "Turn it on?" yes; then
    log warn "the ssh-agent stays off, so your key isn't loaded"
    return 1
  fi
  if ! run_cmd systemctl --user enable --now ssh-agent.socket || ! find_ssh_agent; then
    log error "couldn't turn on the ssh-agent"
    return 1
  fi
}

# Says how the user's shell gets to know the agent, when it doesn't yet.
show_ssh_agent_hint() {
  local agent_socket="$AGENT_UNKNOWN_TO_SHELL"
  if [[ -z $agent_socket ]]; then
    return 0
  fi
  # The number of the user is in the path. This way the line works on other computers too.
  if [[ -n ${XDG_RUNTIME_DIR:-} && $agent_socket == "$XDG_RUNTIME_DIR/"* ]]; then
    agent_socket="\$XDG_RUNTIME_DIR/${agent_socket#"$XDG_RUNTIME_DIR"/}"
  fi
  log info "your shell doesn't know the ssh-agent yet; add this line to its startup file, and open a new terminal: export SSH_AUTH_SOCK=\"$agent_socket\""
}

# Says whether the agent has the key of a .pub file.
#   $1: the full path of the .pub file
ssh_agent_has_key() {
  local loaded_keys key_type key_text
  read -r key_type key_text _ <"$1" || [[ -n ${key_text:-} ]] || return 1
  loaded_keys="$(ssh-add -L 2>/dev/null)" || return 1
  [[ -n $key_text && $'\n'$loaded_keys == *$'\n'"$key_type $key_text"* ]]
}

# Asks before a key goes into an agent that can be on another computer: with "ssh -A",
# SSH_AUTH_SOCK is the agent of the computer that the user came from.
# Exit code: 1 when the key must not be loaded, after saying so.
check_ssh_agent_is_here() {
  if [[ -z ${SSH_CONNECTION:-} || ${SSH_AUTH_SOCK:-} == "$(print_system_agent_socket)" ]]; then
    return 0
  fi
  if ask_yes_or_no "You are signed in over SSH, and the ssh-agent can be the one of the computer you came from. Load this computer's key into it?"; then
    return 0
  fi
  log warn "the key isn't loaded; run dotyard ssh keys on the computer itself, or without ssh -A"
  return 1
}
