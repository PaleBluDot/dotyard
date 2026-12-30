# Reads the command line.
#
# read_command_line sets the flag variables and puts everything else (the command and
# its tools) in COMMAND_ARGUMENTS. warn_unused_flags says when a flag has no effect on the
# command it was given to.

# Flags can go anywhere on the line. Everything else lands in COMMAND_ARGUMENTS.
# Short flags combine: -dv = -d -v.
COMMAND_ARGUMENTS=()
read_command_line() {
  local arg i char
  for arg in "$@"; do
    case "$arg" in
      --dry-run) DRY_RUN=true ;;
      --force)   FORCE=true ;;
      --verbose) VERBOSE=true ;;
      --no-color) NO_COLOR_FLAG=true ;;
      --required) REQUIRED_FLAG=true ;;
      -[!-]*)
        # One dash: walk the letters after it. ${arg:i:1} = 1 char at i.
        for ((i = 1; i < ${#arg}; i++)); do
          char="${arg:i:1}"
          case "$char" in
            d) DRY_RUN=true ;;
            v) VERBOSE=true ;;
            *)
              log error "unknown flag: -$char in $arg (see: dotyard help)"
              exit 2
              ;;
          esac
        done
        ;;
      -*)
        log error "unknown flag: $arg (see: dotyard help)"
        exit 2
        ;;
      *) COMMAND_ARGUMENTS+=("$arg") ;;
    esac
  done
}

# Warn about flags that do nothing for this command (matches the help).
warn_unused_flags() {
  local cmd="$1"
  case "$cmd" in
    link | unlink | update | wipe | doctor | interactive | add | remove) ;;
    *)
      if [[ $DRY_RUN == true ]]; then
        log warn "--dry-run has no effect on '$cmd'"
      fi
      ;;
  esac
  case "$cmd" in
    link | unlink | update | interactive | add | remove) ;;
    *)
      if [[ $FORCE == true ]]; then
        log warn "--force has no effect on '$cmd'"
      fi
      ;;
  esac
  if [[ $REQUIRED_FLAG == true && $cmd != link ]]; then
    log warn "--required has no effect on '$cmd' (only link)"
  fi
}
