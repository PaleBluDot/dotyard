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
      find_dotfiles_repo
      echo "dotyard $(print_dotfiles_version)"
      exit 0
    fi
  done
  create_log_file
  write_to_log_file "DEBUG" "──── run start: dotyard, args: $*"

  read_command_line "$@"
  # "${COMMAND_ARGUMENTS[@]}" on an empty array is an "unbound variable" error in
  # Bash < 4.4 under set -u; the ${COMMAND_ARGUMENTS[@]+...} form avoids it.
  set -- ${COMMAND_ARGUMENTS[@]+"${COMMAND_ARGUMENTS[@]}"}

  log debug "flags: dry-run=$DRY_RUN force=$FORCE verbose=$VERBOSE"
  log debug "log file: ${LOG_FILE:-<none>}"

  # No command = the interactive setup (plan Section 7).
  local cmd="${1:-interactive}"
  if [[ $# -gt 0 ]]; then
    shift
  fi
  COMMAND_NAME="$cmd"
  log debug "command: $cmd, arguments: ${*:-<none>}"

  find_dotfiles_repo
  detect_platform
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
      print_version_title
      cmd_help
      exit 2
      ;;
  esac
  # From curl | bash: install dotyard and stop.
  if [[ $RUNNING_FROM_FILE != true ]]; then
    install_dotyard
    exit 0
  fi
  case "$cmd" in
    interactive | update) print_banner ;;
    help | status | doctor) print_version_title ;;
  esac
  if [[ $cmd != doctor ]]; then
    load_settings
  fi
  case "$cmd" in
    help | list | update) ;;
    *) load_pacman_packages ;;
  esac
  # config.yml follows what's installed (doctor does it after its checks).
  case "$cmd" in
    help | doctor | add | remove | list | update) ;;
    *) match_config_to_installed_tools ;;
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
