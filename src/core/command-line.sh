# Reads the command line.
#
# read_command_line sets the flag variables and puts everything else (the
# command and its tools) in COMMAND_ARGUMENTS. warn_unused_flags says when a
# flag has no effect on the command it was given to.

# What is on the command line apart from the flags: the command, then its tools.
COMMAND_ARGUMENTS=()

# The first word after the command, such as set for "dotyard config set". Empty
# when there is none. Set by main.
COMMAND_FIRST_ARGUMENT=""

# The flags of dotyard ssh.
SSH_IP_FLAG=""             # --ip: the address of this computer
SSH_TAILSCALE_FLAG=false   # --tailscale: use its Tailscale address
SSH_USER_FLAG=""           # --user: the user to sign in as
SSH_PORT_FLAG=""           # --port: the port
SSH_CHANGE_FLAG=false      # --change: show the list of keys again

# Sets the flag variables and COMMAND_ARGUMENTS. Flags can be anywhere on the
# line. Stops the run with exit code 2 for a flag it doesn't know.
#   $@: the command line
read_command_line() {
  local argument
  while [[ $# -gt 0 ]]; do
    argument="$1"
    shift
    case "$argument" in
      --dry-run) DRY_RUN=true ;;
      --force) FORCE=true ;;
      --verbose) VERBOSE=true ;;
      --no-color) NO_COLOR_FLAG=true ;;
      --required) REQUIRED_FLAG=true ;;
      --help) HELP_FLAG=true ;;
      --check) CHECK_ONLY=true ;;
      --path)
        # The next word is the folder.
        if [[ -z ${1:-} || $1 == -* ]]; then
          log error "--path needs a folder, such as: --path ~/dotfiles"
          exit 2
        fi
        PATH_FLAG="$1"
        shift
        ;;
      --tailscale) SSH_TAILSCALE_FLAG=true ;;
      --change) SSH_CHANGE_FLAG=true ;;
      --ip | --user | --port)
        if [[ -z ${1:-} || $1 == -* ]]; then
          log error "$argument needs a value (see: dotyard ssh --help)"
          exit 2
        fi
        case "$argument" in
          --ip) SSH_IP_FLAG="$1" ;;
          --user) SSH_USER_FLAG="$1" ;;
          --port) SSH_PORT_FLAG="$1" ;;
        esac
        shift
        ;;
      -----BEGIN*)
        # Not shown: it can be a private key, pasted by mistake.
        log error "that looks like a private key; never give that to anybody. The public key is the line in the file that ends in .pub"
        exit 2
        ;;
      --version)
        if [[ ${COMMAND_ARGUMENTS[0]:-} != self-update ]]; then
          VERSION_FLAG=true
          continue
        fi
        # After self-update, the next word is the version to install.
        if [[ ! ${1:-} =~ $RELEASE_VERSION_PATTERN ]]; then
          log error "--version needs a version like 1.2.3 (see: dotyard self-update --help)"
          exit 2
        fi
        WANTED_VERSION="$1"
        shift
        ;;
      -[!-]*) read_short_flags "$argument" ;;
      -*)
        log error "unknown flag: $argument (see: dotyard --help)"
        exit 2
        ;;
      *) COMMAND_ARGUMENTS+=("$argument") ;;
    esac
  done
}

# Sets the variables for flags of one letter. They can be combined: -dv is the
# same as -d -v. Stops the run with exit code 2 for a letter it doesn't know.
#   $1: the argument, such as -dv
read_short_flags() {
  local short_flags="$1" position letter
  # Start at 1 to skip the dash.
  for ((position = 1; position < ${#short_flags}; position++)); do
    letter="${short_flags:position:1}"
    case "$letter" in
      d) DRY_RUN=true ;;
      v) VERBOSE=true ;;
      h) HELP_FLAG=true ;;
      V) VERSION_FLAG=true ;;
      *)
        log error "unknown flag: -$letter in $short_flags (see: dotyard --help)"
        exit 2
        ;;
    esac
  done
}

# Warns about flags that do nothing for a command, by the flags it has in
# command-table.sh.
#   $1: the command
warn_unused_flags() {
  local command_name="$1"
  if [[ $DRY_RUN == true ]] && ! command_has_flag "$command_name" --dry-run; then
    log warn "--dry-run has no effect on '$command_name'"
  fi
  if [[ $FORCE == true ]] && ! command_has_flag "$command_name" --force; then
    log warn "--force has no effect on '$command_name'"
  fi
  if [[ $REQUIRED_FLAG == true ]] && ! command_has_flag "$command_name" --required; then
    log warn "--required has no effect on '$command_name' (only link)"
  fi
  if [[ -n $PATH_FLAG ]] && ! command_has_flag "$command_name" --path; then
    log warn "--path has no effect on '$command_name' (only init)"
  fi
  if [[ $1 != ssh && ($SSH_TAILSCALE_FLAG == true || $SSH_CHANGE_FLAG == true || -n $SSH_IP_FLAG$SSH_USER_FLAG$SSH_PORT_FLAG) ]]; then
    log warn "--ip, --tailscale, --user, --port and --change have no effect on '$command_name' (only ssh)"
  fi
  if [[ $CHECK_ONLY == true ]] && ! command_has_flag "$command_name" --check; then
    log warn "--check has no effect on '$command_name' (only self-update)"
  fi
}
