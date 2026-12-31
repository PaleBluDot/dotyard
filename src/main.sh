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
# own command.
add_command_folder_to_path() {
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
  esac
}

# Turns off git's tracing (trace2) for this run, and for the programs it starts. A git
# config can make it write to any file of the user, with text from that config, such as an
# SSH key in authorized_keys. git doesn't read these settings from -c, so safe_git can't
# turn them off. Also when the user set the variables: the text could still come from
# somebody else's config. GIT_TRACE still works.
turn_off_git_tracing() {
  export GIT_TRACE2=0 GIT_TRACE2_EVENT=0 GIT_TRACE2_PERF=0
}

# Unsets the variables that tell git which repo to use, such as GIT_DIR. A git hook
# has them, for example. With them, git would work in that other repo and not in the
# one that dotyard names.
forget_other_git_repo() {
  local variable_name
  # git knows the list. Without git there is nothing to do.
  for variable_name in $(git rev-parse --local-env-vars 2>/dev/null || true); do
    unset "$variable_name"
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
    interactive)
      log error "'interactive' is now called setup: use 'dotyard setup', or just 'dotyard'"
      exit 2
      ;;
    install | uninstall)
      log error "'$1' is gone: use 'dotyard link' (installs and links) or 'dotyard unlink' (removes and unlinks)"
      exit 2
      ;;
    default)
      log error "'default' is gone: pick the tools for this machine with 'dotyard' or 'dotyard link <tool>'"
      exit 2
      ;;
    *)
      log error "unknown command: $1 (see: dotyard --help)"
      exit 2
      ;;
  esac
}

# Says whether a command only prints. Such a command must not write anything: no
# settings file, no log, and nothing in the journal.
#   $1: the command
command_only_prints() {
  case "$1" in
    config) [[ $COMMAND_FIRST_ARGUMENT != set ]] ;;
    info | list | gen-completions) return 0 ;;
    *) return 1 ;;
  esac
}

# Says whether a command works with a mistake in dotyard.conf. These don't use the
# settings, or they help to find the mistake. backup and restore only need the place
# of the repo, see check_config_mistakes_for_backup.
#   $1: the command
command_works_with_config_mistakes() {
  case "$1" in
    config) [[ $COMMAND_FIRST_ARGUMENT == path ]] ;;
    doctor | info | self-update | gen-completions | backup | restore) return 0 ;;
    *) return 1 ;;
  esac
}

# Looks for mistakes in dotyard.conf before backup and restore. A mistake is no
# reason to be without a backup, so there is only a warning, unless the place of the
# repo isn't known. The mistake can be in the line that says it, and in the default
# folder can be another repo: backup would copy the wrong files, and restore would
# not know which files are in the repo and must stay as they are.
# Exit code: stops the run with 1 when the place of the repo isn't known.
check_config_mistakes_for_backup() {
  if [[ -z $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  if [[ -z $REPO_FROM_ENVIRONMENT && -z $(print_setting repo) ]]; then
    log error "dotyard.conf has a mistake in it and no repo setting that can be read, so dotyard doesn't know where your dotfiles repo is; run dotyard doctor to see what is wrong"
    exit 1
  fi
  log warn "dotyard.conf has a mistake in it; run dotyard doctor to see what is wrong"
}

# Does what has to happen before a command: shows its title, reads the settings,
# and makes dotyard.conf match the tools that are installed.
#   $1: the command
prepare_command() {
  local command_name="$1"
  # These don't use the settings. dotyard list tools finds the names itself.
  if command_only_prints "$command_name"; then
    warn_unused_flags "$command_name"
    return 0
  fi
  case "$command_name" in
    # These don't use the list of tools either. backup and restore must not make
    # a settings file: it would be newer than the one in the backup, so restore
    # would skip that one. self-update has to work when the settings are broken.
    # init and config read the settings when they need them, and work without a
    # dotfiles repo.
    backup | restore | self-update | init | config)
      warn_unused_flags "$command_name"
      return 0
      ;;
  esac
  case "$command_name" in
    setup | update) print_banner ;;
    status | doctor) print_version_title ;;
  esac
  # The setup screen writes nothing until the user says yes.
  if [[ $command_name == setup ]]; then
    read_settings_without_writing
    warn_unused_flags "$command_name"
    return 0
  fi
  # doctor first has to check that the tools can be read. It does the next
  # steps itself.
  if [[ $command_name != doctor ]]; then
    load_settings
  fi
  case "$command_name" in
    update) ;;
    *) load_installed_packages ;;
  esac
  case "$command_name" in
    link | unlink | wipe) forget_all_packages_that_are_gone ;;
  esac
  case "$command_name" in
    # status only reads: it shows dotyard.conf as it is.
    status | update | doctor | add | remove | archive) ;;
    link | unlink)
      match_config_to_installed_tools
      warn_about_tools_taken_off
      ;;
    *) match_config_to_installed_tools ;;
  esac
  warn_unused_flags "$command_name"
}

# Says clearly which tools link and unlink have just taken off dotyard.conf, because they
# were removed without dotyard, and how to get them back. Not for the tools on the command
# line: the command itself is about those. In a dry run nothing was taken off.
warn_about_tools_taken_off() {
  local tool
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  while IFS= read -r tool; do
    if [[ -z $tool ]] || list_has_word "${COMMAND_ARGUMENTS[*]}" "$tool"; then
      continue
    fi
    if tool_is_known "$tool"; then
      log warn "$tool: removed without dotyard, so it isn't in dotyard.conf any more; to install it again, run: dotyard link $tool"
    else
      # dotyard only knew its name from the list.
      log warn "$tool: removed without dotyard, so it isn't in dotyard.conf any more; to install it again, put it back in [[tools]] there and run: dotyard link"
    fi
  done <<<"$REMOVED_TOOL_NAMES"
}

# Runs dotyard.
#   $@: the command line
main() {
  restart_without_sudo "$@"
  # Nobody else may write in what this run makes, such as the dotfiles repo: its configs
  # run as the user. A stricter umask of the user stays as it is.
  umask go-w
  # Before the first git call: dotyard --version has one too.
  turn_off_git_tracing
  add_command_folder_to_path
  read_command_line "$@"
  local logged_command_line="$*"
  # From here on, $1 is the command and the rest are its arguments. The + form
  # is for Bash 3.2, where an empty list counts as a variable that isn't set.
  set -- ${COMMAND_ARGUMENTS[@]+"${COMMAND_ARGUMENTS[@]}"}
  # The version and the help come before anything else, so they write nothing,
  # not even the log, and run no command.
  if [[ $VERSION_FLAG == true ]]; then
    find_dotfiles_repo
    echo "dotyard $(print_dotyard_version)"
    exit 0
  fi
  if [[ $HELP_FLAG == true ]]; then
    show_help "${1:-}"
    exit 0
  fi
  COMMAND_NAME="${1:-setup}"
  check_command_exists "$COMMAND_NAME"
  if [[ $# -gt 0 ]]; then
    shift
  fi

  COMMAND_FIRST_ARGUMENT="${1:-}"
  forget_other_git_repo
  # The address for init can have a password in it, and it isn't checked yet.
  if [[ $COMMAND_NAME == init ]]; then
    logged_command_line=init
  fi

  if ! command_only_prints "$COMMAND_NAME"; then
    find_journal
    create_log_file
    write_to_log_file "DEBUG" "──── run start: dotyard, args: $logged_command_line"
    write_to_journal info "run started: dotyard $logged_command_line"
  fi
  log debug "flags: dry-run=$DRY_RUN force=$FORCE verbose=$VERBOSE"
  log debug "log file: ${LOG_FILE:-<none>}"
  log debug "command line: dotyard $logged_command_line"

  find_dotfiles_repo
  detect_platform
  # From "curl ... | bash": install dotyard and stop. Not when the user only
  # asked for something to read, such as dotyard info.
  if [[ $RUNNING_FROM_FILE != true ]] && ! command_only_prints "$COMMAND_NAME"; then
    install_dotyard
    exit 0
  fi
  if ! command_works_with_config_mistakes "$COMMAND_NAME"; then
    stop_at_config_mistakes
  fi
  case "$COMMAND_NAME" in
    backup | restore) check_config_mistakes_for_backup ;;
  esac
  prepare_command "$COMMAND_NAME"
  # Every command has a function: cmd_link, cmd_gen_completions, ...
  # check_command_exists has made sure that this is one of them.
  "cmd_${COMMAND_NAME//-/_}" "$@"
}
