# Where every run starts, after all the other files are loaded.
#
# Loading this file runs nothing. The dotyard launcher and the combined file
# call main on their last line.

# When dotyard was started with sudo, starts it again as the user who did that.
# Otherwise the clone, the links, dotyard.conf and the log would belong to root.
# dotyard asks for sudo itself when it needs it.
#   $@: the command line
restart_without_sudo() {
  # A real root login, or a container, has no SUDO_USER. That is fine.
  if [[ $EUID -ne 0 || -z ${SUDO_USER:-} || $SUDO_USER == root ]]; then
    return 0
  fi
  if [[ -n $SELF_FILE && -f $SELF_FILE ]]; then
    exec sudo -u "$SUDO_USER" -H bash "$SELF_FILE" "$@"
  fi
  # From "curl ... | sudo bash" there is no file to start again.
  echo "[ERROR] don't run the first run with sudo; run it as $SUDO_USER (curl ... | bash). It asks for sudo by itself when needed." >&2
  exit 1
}

# Makes this run also look for commands in ~/.local/bin, where dotyard puts its
# own command and sometimes yq.
add_command_folder_to_path() {
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
  esac
}

# Shows the version and stops the run when --version is on the command line.
# Nothing is written for it, not even the log. After self-update, --version says
# which version to install, so then this does nothing.
#   $@: the command line
show_version_if_asked() {
  local argument
  for argument in "$@"; do
    if [[ $argument == self-update ]]; then
      return 0
    fi
    if [[ $argument == --version ]]; then
      find_dotfiles_repo
      echo "dotyard $(print_dotyard_version)"
      exit 0
    fi
  done
}

# Stops the run with exit code 2 when a command doesn't exist, before anything
# is written.
#   $1: the command
check_command_exists() {
  case "$1" in
    interactive | link | unlink | update | self-update | wipe | status | doctor | help | add | remove | list | backup | restore) ;;
    install | uninstall)
      log error "'$1' is gone: use 'dotyard link' (installs and links) or 'dotyard unlink' (removes and unlinks)"
      exit 2
      ;;
    default)
      log error "'default' is gone (#51): pick the tools for this machine with 'dotyard' or 'dotyard link <tool>'"
      exit 2
      ;;
    *)
      log error "unknown command: $1"
      print_version_title
      cmd_help
      exit 2
      ;;
  esac
}

# Does what has to happen before a command: shows its title, reads the settings,
# and makes dotyard.conf match the tools that are installed.
#   $1: the command
prepare_command() {
  local command_name="$1"
  # These two don't use the list of tools. They must not make a settings file
  # either: it would be newer than the one in the backup, so restore would skip
  # that one.
  case "$command_name" in
    backup | restore)
      warn_unused_flags "$command_name"
      return 0
      ;;
  esac
  case "$command_name" in
    interactive | update) print_banner ;;
    help | status | doctor) print_version_title ;;
  esac
  # doctor first has to check that manifest.yml can be read. It does the next
  # steps itself.
  if [[ $command_name != doctor ]]; then
    load_settings
  fi
  case "$command_name" in
    help | list | update) ;;
    *) load_pacman_packages ;;
  esac
  case "$command_name" in
    # status only reads: it shows dotyard.conf as it is.
    help | list | status | update | doctor | add | remove) ;;
    *) match_config_to_installed_tools ;;
  esac
  warn_unused_flags "$command_name"
}

# Runs dotyard.
#   $@: the command line
main() {
  restart_without_sudo "$@"
  add_command_folder_to_path
  show_version_if_asked "$@"
  find_journal
  create_log_file
  write_to_log_file "DEBUG" "──── run start: dotyard, args: $*"
  write_to_journal info "run started: dotyard $*"

  read_command_line "$@"
  # From here on, $1 is the command and the rest are its tools. The + form is
  # for Bash 3.2, where an empty list counts as a variable that isn't set.
  set -- ${COMMAND_ARGUMENTS[@]+"${COMMAND_ARGUMENTS[@]}"}
  log debug "flags: dry-run=$DRY_RUN force=$FORCE verbose=$VERBOSE"
  log debug "log file: ${LOG_FILE:-<none>}"

  COMMAND_NAME="${1:-interactive}"
  if [[ $# -gt 0 ]]; then
    shift
  fi
  log debug "command: $COMMAND_NAME, arguments: ${*:-<none>}"

  find_dotfiles_repo
  detect_platform
  check_command_exists "$COMMAND_NAME"
  # From "curl ... | bash": install dotyard and stop.
  if [[ $RUNNING_FROM_FILE != true ]]; then
    install_dotyard
    exit 0
  fi
  # self-update has nothing to do with the tools, so it doesn't read or write
  # their settings. It also has to work when those are broken.
  if [[ $COMMAND_NAME == self-update ]]; then
    warn_unused_flags self-update
    cmd_self_update "$@"
    exit 0
  fi
  prepare_command "$COMMAND_NAME"
  # Every command has a function: cmd_link, cmd_status, ... check_command_exists
  # has made sure that this is one of them.
  "cmd_$COMMAND_NAME" "$@"
}
