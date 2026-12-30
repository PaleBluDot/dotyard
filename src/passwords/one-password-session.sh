# Signs in to the 1Password CLI (op).
#
# dotyard asks for the password once in a run. It keeps the session in this process, and
# only op gets it: not the hooks, package managers and other programs that dotyard
# starts. Nothing stays behind when the run ends.
#
# With the setting keep_password_session, the sign-in counts for every run until shutdown.
# op's own sign-in ends after 30 minutes without use, and only counts in the shell that
# asked. So the session is then saved in $XDG_RUNTIME_DIR/dotyard-op-session. Only the user
# can read that file, it is in memory and not on disk, and it is gone at shutdown. A
# background process uses the session every 20 minutes, so that it doesn't end. The other
# side of that: until shutdown, everything that runs as this user can read the user's
# vaults without the password.
#
# When the setting isn't true any more, dotyard ends that session. The name of the file
# says that it is dotyard's own: one that the user saved with a script, such as op-session
# in the same folder, isn't used or deleted.

# Where the session is saved with keep_password_session.
ONE_PASSWORD_SESSION_FILE="${XDG_RUNTIME_DIR:-}/dotyard-op-session"

# true once this run has asked for the password. It asks only once.
ONE_PASSWORD_SIGN_IN_TRIED=false

# Takes the sessions of op out of the environment. They stay variables of this process,
# where run_op finds them. It is called right below, before anything else is started: the
# user's shell can have a session too.
hide_one_password_sessions() {
  local variable_name
  for variable_name in "${!OP_SESSION_@}"; do
    export -n "${variable_name?}"
  done
}
hide_one_password_sessions

# Runs op with its sessions. The ( ) keep those out of the environment of everything else.
#   $@: the arguments for op
# Exit code: op's.
run_op() {
  (
    for variable_name in "${!OP_SESSION_@}"; do
      export "${variable_name?}"
    done
    exec op "$@"
  )
}

# Says whether the session stays open until shutdown: the setting keep_password_session
# is true, and there is a folder in memory for it. macOS has none.
one_password_session_is_kept() {
  [[ $(print_setting keep_password_session) == true && -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR ]]
}

# Says whether op can read the vaults now. Asks for the list of vaults, because
# "op whoami" also succeeds with a session that has ended.
one_password_is_signed_in() {
  run_op vault list >/dev/null 2>&1
}

# Sets the session variables from the output of "op signin", which has lines
# such as: export OP_SESSION_abc="xyz". Every other line is skipped. The text is
# never run as code.
#   $1: the text
load_one_password_session() {
  local line
  while IFS= read -r line; do
    if [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]]; then
      # Not exported: see run_op.
      printf -v "${BASH_REMATCH[1]}" '%s' "${BASH_REMATCH[2]}"
    fi
  done <<<"$1"
}

# Uses the session that op has, or the saved one when sessions are kept. Never asks
# anything.
# Exit code: 1 when op still isn't signed in.
use_one_password_session() {
  if ! one_password_is_signed_in; then
    if ! one_password_session_is_kept || [[ ! -r $ONE_PASSWORD_SESSION_FILE ]]; then
      return 1
    fi
    load_one_password_session "$(cat "$ONE_PASSWORD_SESSION_FILE")"
    one_password_is_signed_in || return 1
  fi
  keep_one_password_session_alive
}

# Asks for the 1Password password. When sessions are kept, saves this one for the next
# runs.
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
  if one_password_session_is_kept; then
    # umask 077: only the user can read the file. In a subshell, so that it
    # doesn't count for other files.
    (umask 077 && printf '%s\n' "$session" >"$ONE_PASSWORD_SESSION_FILE")
  fi
  keep_one_password_session_alive
}

# Starts the background process that uses the session every 20 minutes
# (OPSIGNIN_INTERVAL in the environment changes that, in seconds). Does nothing when
# sessions aren't kept, when there is no saved session or when the process already runs.
keep_one_password_session_alive() {
  local process_id_file="$ONE_PASSWORD_SESSION_FILE.keepalive" process_id=""
  if ! one_password_session_is_kept || [[ ! -r $ONE_PASSWORD_SESSION_FILE ]]; then
    return 0
  fi
  if [[ -r $process_id_file ]]; then
    process_id="$(<"$process_id_file")"
  fi
  # kill -0 only asks whether the process exists.
  if [[ -n $process_id ]] && kill -0 "$process_id" 2>/dev/null; then
    return 0
  fi

  # The process stops when the file is gone. When keep_password_session isn't true any
  # more, or 1Password refuses the session, it removes the file and stops too. nohup and
  # the subshell keep it running after dotyard has ended.
  (
    nohup bash -c '
      session_file=$1
      seconds_between_calls=$2
      config_file=$3
      while sleep "$seconds_between_calls"; do
        [[ -r $session_file ]] || exit 0
        if ! grep -q "^[[:space:]]*keep_password_session[[:space:]]*=[[:space:]]*true" "$config_file"; then
          rm -f "$session_file"
          exit 0
        fi
        while IFS= read -r line; do
          [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]] &&
            export "${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"
        done <"$session_file"
        op vault list >/dev/null 2>&1 || { rm -f "$session_file"; exit 0; }
      done
    ' keep-op-session "$ONE_PASSWORD_SESSION_FILE" "${OPSIGNIN_INTERVAL:-1200}" "$DOTYARD_CONFIG" >/dev/null 2>&1 &
    echo $! >"$process_id_file"
  )
}

# Ends the session that dotyard saved, when keep_password_session isn't true any more.
end_unwanted_one_password_session() {
  if ! one_password_session_is_kept && [[ -e $ONE_PASSWORD_SESSION_FILE ]] &&
    rm -f "$ONE_PASSWORD_SESSION_FILE"; then
    log info "1Password: ended the session that dotyard kept, because keep_password_session isn't true any more"
  fi
}

# Makes sure op is signed in: with the session it has, with a saved one, or by
# asking for the password on the terminal. It asks at most once per run.
# Exit code: 1 when op isn't signed in afterwards.
sign_in_to_1password() {
  end_unwanted_one_password_session
  if use_one_password_session; then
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
