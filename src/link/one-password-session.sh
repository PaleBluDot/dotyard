# Signs in to the 1Password CLI (op) once, for every shell, until shutdown.
#
# op's own sign-in ends after 30 minutes without use, and only counts in the
# shell that asked. So the session is saved in a file that all shells of this
# user can load: $XDG_RUNTIME_DIR/op-session. Only the user can read it, it is
# in memory and not on disk, and it is gone at shutdown. A background process
# uses the session every 20 minutes, so that it doesn't end.
#
# The other side of that: until shutdown, everything that runs as this user can
# read the user's vaults without the password.
#
# The opsignin function in the dotfiles repo does the same with the same file,
# so signing in with one of them counts for both.

# true once this run has asked for the password. It asks only once.
ONE_PASSWORD_SIGN_IN_TRIED=false

# Says whether op can read the vaults now. Asks for the list of vaults, because
# "op whoami" also succeeds with a session that has ended.
one_password_is_signed_in() {
  op vault list >/dev/null 2>&1
}

# Exports the session variables from the output of "op signin", which has lines
# such as: export OP_SESSION_abc="xyz". Every other line is skipped. The text is
# never run as code.
#   $1: the text
load_one_password_session() {
  local line
  while IFS= read -r line; do
    if [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]]; then
      export "${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"
    fi
  done <<<"$1"
}

# Uses the saved session when op isn't signed in yet. Never asks anything.
# Exit code: 1 when op still isn't signed in.
use_saved_one_password_session() {
  local session_file="${XDG_RUNTIME_DIR:-}/op-session"
  if ! one_password_is_signed_in && [[ -n ${XDG_RUNTIME_DIR:-} && -r $session_file ]]; then
    load_one_password_session "$(cat "$session_file")"
  fi
  one_password_is_signed_in || return 1
  keep_one_password_session_alive
}

# Asks for the 1Password password, and saves the session for the other shells.
# Its messages start with "opsignin", the name users know it by.
# Exit code: 1 when signing in failed.
ask_one_password_sign_in() {
  local session
  if ! session="$(op signin)" || [[ -z $session ]]; then
    echo "opsignin: 1Password sign-in failed or was cancelled" >&2
    return 1
  fi
  load_one_password_session "$session"
  if ! one_password_is_signed_in; then
    echo "opsignin: signed in, but 1Password still says signed out" >&2
    return 1
  fi
  if [[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR ]]; then
    # umask 077: only the user can read the file. In a subshell, so that it
    # doesn't count for other files.
    (umask 077 && printf '%s\n' "$session" >"$XDG_RUNTIME_DIR/op-session")
  fi
  keep_one_password_session_alive
}

# Starts the background process that uses the session every 20 minutes
# (OPSIGNIN_INTERVAL in the environment changes that, in seconds). Does nothing
# when there is no saved session or when the process already runs.
keep_one_password_session_alive() {
  local session_file="${XDG_RUNTIME_DIR:-}/op-session"
  local process_id_file="$session_file.keepalive" process_id=""
  if [[ -z ${XDG_RUNTIME_DIR:-} || ! -r $session_file ]]; then
    return 0
  fi
  if [[ -r $process_id_file ]]; then
    process_id="$(<"$process_id_file")"
  fi
  # kill -0 only asks whether the process exists.
  if [[ -n $process_id ]] && kill -0 "$process_id" 2>/dev/null; then
    return 0
  fi

  # The process stops when the file is gone. When 1Password refuses the session,
  # it removes the file and stops too. nohup and the subshell keep it running
  # after dotyard has ended.
  (
    nohup bash -c '
      session_file=$1
      seconds_between_calls=$2
      while sleep "$seconds_between_calls"; do
        [[ -r $session_file ]] || exit 0
        while IFS= read -r line; do
          [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]] &&
            export "${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"
        done <"$session_file"
        op vault list >/dev/null 2>&1 || { rm -f "$session_file"; exit 0; }
      done
    ' keep-op-session "$session_file" "${OPSIGNIN_INTERVAL:-1200}" >/dev/null 2>&1 &
    echo $! >"$process_id_file"
  )
}

# Makes sure op is signed in: with the session it has, with the saved one, or by
# asking for the password on the terminal. It asks at most once per run.
# Exit code: 1 when op isn't signed in afterwards.
sign_in_to_one_password_once() {
  if use_saved_one_password_session; then
    return 0
  fi
  if [[ $ONE_PASSWORD_SIGN_IN_TRIED == true ]]; then
    return 1
  fi
  ONE_PASSWORD_SIGN_IN_TRIED=true
  has_terminal || return 1
  log info "1Password: signed out; signing in (op signin asks for your password)"
  ask_one_password_sign_in </dev/tty 2>/dev/tty
}
