# Where every run starts, after all the other files are loaded.
#
# main reads the command line, finds the dotfiles repo, prepares what the
# command needs and runs it. Nothing runs when this file is loaded: the dotyard
# launcher and the combined file call main on their last line.

main() {
  # No need to start dotyard with sudo: it asks for sudo itself when a
  # tool has system files. Started with sudo anyway: run as the user who ran
  # it, so the clone, links, config.yml and log stay theirs (sudo doesn't
  # ask again). A real root login or a container has no SUDO_USER.
  if [[ $EUID -eq 0 && -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then
    if [[ -n $SELF_FILE && -f $SELF_FILE ]]; then
      exec sudo -u "$SUDO_USER" -H bash "$SELF_FILE" "$@"
    fi
    echo "[ERROR] don't run the first run with sudo; run it as $SUDO_USER (curl ... | bash). It asks for sudo by itself when needed." >&2
    exit 1
  fi
  # This run always looks in ~/.local/bin too: dotyard puts its own
  # command (and yq on Debian/Ubuntu) there. Only for this process.
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
  esac
  # --version (anywhere on the line): one line and stop, before the log,
  # config.yml or the package cache, so it's quick and changes nothing.
  local arg
  for arg in "$@"; do
    if [[ $arg == --version ]]; then
      resolve_dotfiles
      echo "dotyard $(_version)"
      exit 0
    fi
  done
  init_log
  _log_to_file "DEBUG" "──── run start: dotyard, args: $*"

  parse_args "$@"
  # "${ARGS[@]}" on an empty array is an "unbound variable" error in
  # Bash < 4.4 under set -u; the ${ARGS[@]+...} form avoids it.
  set -- ${ARGS[@]+"${ARGS[@]}"}

  log debug "flags: dry-run=$DRY_RUN force=$FORCE verbose=$VERBOSE"
  log debug "log file: ${LOG_FILE:-<none>}"

  # No command = the interactive setup (plan Section 7).
  local cmd="${1:-interactive}"
  if [[ $# -gt 0 ]]; then
    shift
  fi
  LOG_CMD="$cmd"
  log debug "command: $cmd, arguments: ${*:-<none>}"

  resolve_dotfiles
  detect_os
  # Not a command: say so and show the help before anything is read or
  # written (a typo used to write config.yml first).
  case "$cmd" in
    interactive | link | unlink | update | wipe | status | doctor | help | add | remove | list) ;;
    install | uninstall)
      log error "'$cmd' is gone: use 'dotyard link' (installs and links) or 'dotyard unlink' (removes and unlinks)"
      exit 2
      ;;
    default)
      log error "'default' is gone (#51): pick the tools for this machine with 'dotyard' or 'dotyard link <tool>'"
      exit 2
      ;;
    *)
      log error "unknown command: $cmd"
      _title
      cmd_help
      exit 2
      ;;
  esac
  # From curl | bash: install dotyard and stop.
  if [[ $RUNNING_FROM_FILE != true ]]; then
    _self_install
    exit 0
  fi
  case "$cmd" in
    interactive | update) _banner ;;
    help | status | doctor) _title ;;
  esac
  if [[ $cmd != doctor ]]; then
    load_settings
  fi
  case "$cmd" in
    help | list | update) ;;
    *) pkg_cache_load ;;
  esac
  # config.yml follows what's installed (doctor does it after its checks).
  case "$cmd" in
    help | doctor | add | remove | list | update) ;;
    *) _config_sync ;;
  esac
  warn_unused_flags "$cmd"

  case "$cmd" in
    interactive) cmd_interactive ;;
    add)       cmd_add "$@" ;;
    remove)    cmd_remove "$@" ;;
    link)      cmd_link "$@" ;;
    unlink)    cmd_unlink "$@" ;;
    update)    cmd_update "$@" ;;
    wipe)      cmd_wipe "$@" ;;
    status)    cmd_status "$@" ;;
    doctor)    cmd_doctor "$@" ;;
    list)      cmd_list "$@" ;;
    help)      cmd_help "$@" ;;
  esac
}
