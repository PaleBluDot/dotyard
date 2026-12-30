# Signs in to 1Password and fills in files that hold op:// references.
#
# opsignin signs in once for all shells. create_file_with_secrets writes the filled-in file
# outside the repo, readable only by the user.

# opsignin — sign in to the 1Password CLI once, for every shell, until shutdown.
#
# A plain op signin lasts 30 minutes unused and only in the shell that ran
# it. opsignin keeps one session for all of them instead:
#   - uses the shared session when it still works (no password);
#   - otherwise asks for your 1Password password (op signin) and saves the
#     session to $XDG_RUNTIME_DIR/op-session: owner-only, in memory (tmpfs),
#     gone at shutdown. New shells load it (config/shell/env);
#   - keeps it alive: a background loop makes one 1Password call every 20
#     minutes (OPSIGNIN_INTERVAL seconds, default 1200), so the 30-minute
#     idle limit never comes (if 1Password ends it anyway, the next opsignin
#     asks again).
# The trade-off: until shutdown (or opsignout), anything running as you can
# use your vaults without the password.
#
# sshkeys, sshregister, sshauthorize and dotyard sign in through this,
# so after a reboot the first one to need 1Password asks, once.
#
# Usage:
#   opsignin           signed in after this (asks only when needed)
#   opsignin --check   signed in? Loads the shared session; never asks
#   opsignout          end it (functions/opsignout)
opsignin() {
  local file="${XDG_RUNTIME_DIR:-}/op-session" session
  if ! command -v op >/dev/null 2>&1; then
    echo "opsignin: op (1Password CLI) isn't installed" >&2
    return 1
  fi

  # Signed in = a call that needs a valid session works (op whoami
  # reports a token that has already expired).
  if ! op vault list >/dev/null 2>&1 && [[ -n ${XDG_RUNTIME_DIR:-} && -r $file ]]; then
    _opsignin_load "$file"
  fi
  if op vault list >/dev/null 2>&1; then
    _opsignin_keepalive
    return 0
  fi
  [[ ${1:-} == --check ]] && return 1

  if ! session=$(op signin) || [[ -z $session ]]; then
    echo "opsignin: 1Password sign-in failed or was cancelled" >&2
    return 1
  fi
  _opsignin_load /dev/stdin <<<"$session"
  if ! op vault list >/dev/null 2>&1; then
    echo "opsignin: signed in, but 1Password still says signed out" >&2
    return 1
  fi
  if [[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR ]]; then
    (umask 077 && printf '%s\n' "$session" >"$file")
  fi
  _opsignin_keepalive
}

# _opsignin_load <file> — export the OP_SESSION_<account> lines in it, and
# nothing else (it's never run as a script).
_opsignin_load() {
  local line name value
  while IFS= read -r line || [[ -n $line ]]; do
    [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]] || continue
    if [[ -n ${BASH_VERSION:-} ]]; then
      name=${BASH_REMATCH[1]} value=${BASH_REMATCH[2]}
    else
      # shellcheck disable=SC2154
      name=${match[1]} value=${match[2]}
    fi
    export "$name=$value"
  done <"$1"
}

# _opsignin_keepalive — one background loop per boot: every 20 minutes a
# 1Password call with the shared session; stops when the file is gone
# (opsignout) or 1Password refuses it (then forgets the file).
_opsignin_keepalive() {
  local file="${XDG_RUNTIME_DIR:-}/op-session" pidfile="${XDG_RUNTIME_DIR:-}/op-session.keepalive" pid=""
  [[ -n ${XDG_RUNTIME_DIR:-} && -r $file ]] || return 0
  [[ -r $pidfile ]] && pid=$(<"$pidfile")
  [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null && return 0
  # In a subshell: no job-control message, and it outlives this shell.
  (
    nohup bash -c '
      file=$1
      while sleep "$2"; do
        [[ -r $file ]] || exit 0
        while IFS= read -r line; do
          [[ $line =~ ^export\ (OP_SESSION_[A-Za-z0-9_]+)=\"?([A-Za-z0-9_-]+)\"?$ ]] &&
            export "${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"
        done <"$file"
        op vault list >/dev/null 2>&1 || { rm -f "$file"; exit 0; }
      done
    ' _ "$file" "${OPSIGNIN_INTERVAL:-1200}" >/dev/null 2>&1 &
    echo $! >"$pidfile"
  )
}

# The 1Password CLI signed in, or signed in now, through the opsignin
# function above: the session every shell shares
# until shutdown when there is one, otherwise op signin asks for your
# password, once per run, and the session is shared from then on. Hooks
# (the ssh functions) get it too. No terminal, or cancelled: false, and the
# caller's op call says what failed.
ONE_PASSWORD_SIGN_IN_TRIED=false
sign_in_to_one_password_once() {
  opsignin --check && return 0
  [[ $ONE_PASSWORD_SIGN_IN_TRIED == true ]] && return 1
  ONE_PASSWORD_SIGN_IN_TRIED=true
  { : </dev/tty; } 2>/dev/null || return 1
  log info "1Password: signed out; signing in (op signin asks for your password)"
  opsignin </dev/tty 2>/dev/tty
}

# Fill a repo file's op:// references with op inject and write the result
# to dest, outside the repo, owner-only. The result is written next to dest
# and renamed into place, so an old symlink is replaced, never written
# through (that would put the real values into the repo).
#
# The header records the source's SHA-256. When it still matches, the file
# is left alone without calling op (no 1Password unlock prompt on every
# update); --force fills it in again anyway, for values changed in 1Password.
create_file_with_secrets() {
  local tool="$1" src_path="$2" dest="$3"
  local dest_path="$HOME/$3" shown="~/$3" tmp err src_hash
  local first="# GENERATED FILE: do not edit. Changes here are overwritten."
  if [[ ! -f $src_path ]]; then
    log error "$tool: source ${src_path#"$DOTYARD_REPO"/} doesn't exist"
    return 1
  fi
  src_hash="$(calculate_sha256 <"$src_path")"
  if [[ $FORCE != true && -f $dest_path && ! -L $dest_path && $(head -n 1 "$dest_path") == "$first" ]] &&
    head -n 5 "$dest_path" | grep -qxF "# Source-SHA256: $src_hash"; then
    log success "$tool: already up to date: $shown (source unchanged; --force fills it in from 1Password again)"
    return 0
  fi
  if ! command -v op >/dev/null 2>&1; then
    log warn "$tool: $shown needs the 1Password CLI (op) to fill in its op:// references; skipped"
    return 1
  fi
  if is_inside_dotfiles_repo "$(dirname "$dest_path")"; then
    log error "$tool: $shown is inside the repo; not writing secrets there"
    return 1
  fi
  if [[ -d $dest_path && ! -L $dest_path ]]; then
    log warn "$tool: $shown is a real folder; left it alone"
    return 1
  fi
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would fill $shown from ${src_path#"$DOTYARD_REPO"/} with op inject (owner-only)"
    return 0
  fi

  sign_in_to_one_password_once || true
  mkdir -p "$(dirname "$dest_path")"
  tmp="$(mktemp "$(dirname "$dest_path")/.dotyard-inject.XXXXXX")"
  log info "running: op inject -i ${src_path#"$DOTYARD_REPO"/} -o $shown"
  if ! err="$(op inject -f -i "$src_path" -o "$tmp" 2>&1 >/dev/null)"; then
    rm -f "$tmp"
    log error "$tool: op inject failed for $shown (is 1Password unlocked?): $err"
    return 1
  fi
  chmod 600 "$tmp"

  # Up to date = same content and source under the 5-line header (the
  # header's time is when the content last changed, so it isn't compared).
  if [[ -f $dest_path && ! -L $dest_path && $(head -n 1 "$dest_path") == "$first" ]] &&
    head -n 5 "$dest_path" | grep -qxF "# Source-SHA256: $src_hash" &&
    tail -n +6 "$dest_path" | cmp -s - "$tmp"; then
    rm -f "$tmp"
    SOMETHING_CHANGED=false
    log success "$tool: already up to date: $shown (filled in from 1Password)"
    return 0
  fi
  if [[ -L $dest_path ]]; then
    log info "$tool: replacing the symlink $shown with the filled-in file"
  fi
  {
    printf '%s\n' "$first" \
      "# Source: $(shorten_home_path "$src_path") (op:// references filled in by op inject)" \
      "# Source-SHA256: $src_hash" \
      "# Edit the source, then run: dotyard link $tool" \
      "# Generated: $(current_timestamp)"
    cat "$tmp"
  } >"$tmp.full"
  chmod 600 "$tmp.full"
  rm -f "$tmp"
  mv -f "$tmp.full" "$dest_path"
  log success "$tool: filled $shown from ${src_path#"$DOTYARD_REPO"/} (owner-only)"
}
