# Where every run starts, after all the other files are loaded.
#
# Loading this file runs nothing. The dotyard launcher and the combined file
# call main on their last line.

# When dotyard was started with sudo, starts it again as the user who did that.
# Otherwise the clone, the links, config.yml and the log would belong to root.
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

# Shows the version and stops the run when --version or -V is on the command line.
# Nothing is read or written for it, not even the log.
#   $@: the command line
show_version_if_asked() {
  local argument
  for argument in "$@"; do
    if [[ $argument == --version || $argument == -V ]]; then
      find_dotfiles_repo
      echo "dotyard $(print_dotfiles_version)"
      exit 0
    fi
  done
}

# Stops the run with exit code 2 when a command doesn't exist, before anything
# is written.
#   $1: the command
check_command_exists() {
  if command_exists "$1"; then
    return 0
  fi
  case "$1" in
    help)
      log error "there is no help command: use 'dotyard --help' or 'dotyard <command> --help'"
      exit 2
      ;;
    install | uninstall)
      log error "'$1' is gone: use 'dotyard link' (installs and links) or 'dotyard unlink' (removes and unlinks)"
      exit 2
      ;;
    default)
      log error "'default' is gone (#51): pick the tools for this machine with 'dotyard' or 'dotyard link <tool>'"
      exit 2
      ;;
    *)
      log error "unknown command: $1 (see: dotyard --help)"
      exit 2
      ;;
  esac
}

# Does what has to happen before a command: shows its title, reads the settings,
# and makes config.yml match the tools that are installed.
#   $1: the command
prepare_command() {
  local command_name="$1"
  # These don't use the list of tools. backup and restore must not make a
  # settings file either: it would be newer than the one in the backup, so
  # restore would skip that one.
  case "$command_name" in
    backup | restore | info | gen-completions)
      warn_unused_flags "$command_name"
      return 0
      ;;
  esac
  case "$command_name" in
    interactive | update) print_banner ;;
    status | doctor) print_version_title ;;
  esac
  # doctor first has to check that manifest.yml can be read. It does the next
  # steps itself.
  if [[ $command_name != doctor ]]; then
    load_settings
  fi
  case "$command_name" in
    list | update) ;;
    *) load_pacman_packages ;;
  esac
  case "$command_name" in
    list | update | doctor | add | remove) ;;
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
  read_command_line "$@"
  local original_command_line="$*"
  # From here on, $1 is the command and the rest are its arguments. The + form
  # is for Bash 3.2, where an empty list counts as a variable that isn't set.
  set -- ${COMMAND_ARGUMENTS[@]+"${COMMAND_ARGUMENTS[@]}"}
  # Help comes before anything else, so it writes nothing and runs nothing.
  if [[ $HELP_FLAG == true ]]; then
    show_help "${1:-}"
    exit 0
  fi
  COMMAND_NAME="${1:-interactive}"
  if [[ $# -gt 0 ]]; then
    shift
  fi

  if ! command_only_prints "$COMMAND_NAME"; then
    create_log_file
  fi
  write_to_log_file "DEBUG" "──── run start: dotyard, args: $original_command_line"
  log debug "flags: dry-run=$DRY_RUN force=$FORCE verbose=$VERBOSE"
  log debug "log file: ${LOG_FILE:-<none>}"
  log debug "command: $COMMAND_NAME, arguments: ${*:-<none>}"

  find_dotfiles_repo
  detect_platform
  check_command_exists "$COMMAND_NAME"
  # From "curl ... | bash": install dotyard and stop. Not when the user only
  # asked for something to read, such as dotyard info.
  if [[ $RUNNING_FROM_FILE != true ]] && ! command_only_prints "$COMMAND_NAME"; then
    install_dotyard
    exit 0
  fi
  prepare_command "$COMMAND_NAME"
  # Every command has a function: cmd_link, cmd_gen_completions, ...
  # check_command_exists has made sure that this is one of them.
  "cmd_${COMMAND_NAME//-/_}" "$@"
}
