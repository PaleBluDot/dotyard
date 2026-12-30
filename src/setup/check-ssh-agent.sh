# Checks the ssh-agent, for dotyard doctor.
#
# On Linux without the 1Password app, the ssh-agent holds the user's keys for
# ssh and for signing commits. It keeps them in memory, so they are gone after a
# restart. The sshkeys function in the dotfiles repo loads them again. This only
# looks: it changes nothing and asks nothing.

# Prints the fingerprint of a public key, such as SHA256:abc.
#   $1: the file with the key, or - to read the key from stdin
print_key_fingerprint() {
  ssh-keygen -lf "$1" 2>/dev/null | awk '{ print $2 }' || true
}

# Prints the fingerprint of the key that git signs with. Nothing when git has no
# key or it can't be found.
print_signing_key_fingerprint() {
  local signing_key
  signing_key="$(safe_git config --get user.signingkey 2>/dev/null)" || true
  # A ~ at the start is the home folder.
  local key_file="${signing_key/#\~/$HOME}"
  if [[ $signing_key == key::* ]]; then
    # The key itself is in the setting, after key::.
    print_key_fingerprint - <<<"${signing_key#key::}"
  elif [[ -n $signing_key && -f $key_file ]]; then
    print_key_fingerprint "$key_file"
  fi
}

# Prints one line that says how the agent is.
# Exit code: 0 when it is fine, 1 when it is off, 2 when it has no keys, 3 when
# it doesn't have the key that git signs with.
describe_ssh_agent() {
  local agent_status=0 loaded_keys key_count host_name signing_fingerprint host_fingerprint="" description
  if [[ -S $HOME/.1password/agent.sock || -S "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock" ]]; then
    echo "1Password's own agent is running; nothing to load"
    return 0
  fi

  # Exit code 0: there are keys. 1: there are none. 2: there is no agent.
  loaded_keys="$(ssh-add -l 2>/dev/null)" || agent_status=$?
  if [[ $agent_status -eq 2 ]]; then
    echo "off (no agent at ${SSH_AUTH_SOCK:-SSH_AUTH_SOCK not set}); run: sshkeys"
    return 1
  fi
  if [[ $agent_status -eq 1 ]]; then
    echo "on, but no keys loaded, so no ssh logins or signed commits yet; run: sshkeys"
    return 2
  fi

  key_count=0
  if [[ $agent_status -eq 0 ]]; then
    key_count="$(grep -c . <<<"$loaded_keys")" || true
  fi
  signing_fingerprint="$(print_signing_key_fingerprint)"
  if [[ -n $signing_fingerprint && $loaded_keys != *"$signing_fingerprint"* ]]; then
    echo "$key_count key(s) loaded, but not the git signing key; run: sshkeys"
    return 3
  fi

  # This machine's own key has the name of the machine, without the domain.
  host_name="$(uname -n)"
  host_name="${host_name%%.*}"
  if [[ -f $HOME/.ssh/$host_name.pub ]]; then
    host_fingerprint="$(print_key_fingerprint "$HOME/.ssh/$host_name.pub")"
  fi
  description="on, $key_count key(s) loaded"
  if [[ -n $signing_fingerprint ]]; then
    description+=", signing key included"
  fi
  if [[ -z $host_fingerprint || $loaded_keys != *"$host_fingerprint"* ]]; then
    description+=", not this machine's ($host_name)"
  fi
  echo "$description"
}

# For doctor: checks the ssh-agent, on machines that need it. An agent that is
# off is a failed check. Missing keys are a warning, because that is normal
# after a restart.
check_ssh_agent() {
  local description exit_code=0
  if ! git_signs_through_ssh_agent; then
    log debug "ssh-agent: 1Password's (or nothing to check on $DOTYARD_OS)"
    return 0
  fi
  description="$(describe_ssh_agent 2>&1)" || exit_code=$?
  case "$exit_code" in
    0) report_passed_check "ssh-agent: $description" ;;
    1) report_failed_check "ssh-agent: $description (or: dotyard link ssh)" ;;
    *) log warn "ssh-agent: $description (or: dotyard link ssh)" ;;
  esac
}
