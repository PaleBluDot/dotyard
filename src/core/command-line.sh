# Reads the command line.
#
# read_command_line sets the flag variables and puts everything else (the
# command and its tools) in COMMAND_ARGUMENTS. warn_unused_flags says when a
# flag has no effect on the command it was given to.

# What is on the command line apart from the flags: the command, then its tools.
COMMAND_ARGUMENTS=()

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
      --check) CHECK_ONLY=true ;;
      --version)
        # Only for self-update: main has already answered any other --version.
        if [[ ! ${1:-} =~ $RELEASE_VERSION_PATTERN ]]; then
          log error "--version needs a version like 1.2.3 (see: dotyard help self-update)"
          exit 2
        fi
        WANTED_VERSION="$1"
        shift
        ;;
      -[!-]*) read_short_flags "$argument" ;;
      -*)
        log error "unknown flag: $argument (see: dotyard help)"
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
      *)
        log error "unknown flag: -$letter in $short_flags (see: dotyard help)"
        exit 2
        ;;
    esac
  done
}

# Warns about flags that do nothing for a command. The lists here have to match
# the help texts.
#   $1: the command
warn_unused_flags() {
  local command_name="$1"
  case "$command_name" in
    link | unlink | update | self-update | wipe | doctor | interactive | add | remove | backup | restore) ;;
    *)
      if [[ $DRY_RUN == true ]]; then
        log warn "--dry-run has no effect on '$command_name'"
      fi
      ;;
  esac
  case "$command_name" in
    link | unlink | update | interactive | add | remove) ;;
    *)
      if [[ $FORCE == true ]]; then
        log warn "--force has no effect on '$command_name'"
      fi
      ;;
  esac
  if [[ $REQUIRED_FLAG == true && $command_name != link ]]; then
    log warn "--required has no effect on '$command_name' (only link)"
  fi
  if [[ $CHECK_ONLY == true && $command_name != self-update ]]; then
    log warn "--check has no effect on '$command_name' (only self-update)"
  fi
}
