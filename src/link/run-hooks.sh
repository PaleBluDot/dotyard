# Runs the hooks of a tool: first the general one that ships with dotyard, then
# the user's personal one. config/find-hooks.sh finds them.
#
# A hook does what a package and links can't. link, update and the setup screen
# run it after the tool's package and links. docs/hooks.md is the interface for
# people who write one. A hook gets:
# - --dry-run, --verbose and --force, when dotyard got them;
# - in its environment: DOTYARD_REPO, DOTYARD_OS, DOTYARD_PLATFORM,
#   DOTYARD_TOOL, DOTYARD_COMMAND (link, update or interactive) and PKG_MANAGER,
#   and the old DOTFILES_* names.
# It prints nothing when there was nothing to do. Anything it prints counts as a
# change, except a line "next: <text>": that is something for the user to do,
# and goes in the list at the end of the run.

# What the user has to do by hand, one per line: "tool: what to do".
NEXT_STEPS=""

# Runs a command with the variable names of the old dotfiles script, which the
# user's own hooks and theme hook may still read. Only that command gets them.
#   $@: the command and its arguments
# Exit code: the command's.
run_with_old_variable_names() {
  DOTFILES="$DOTYARD_REPO" DOTFILES_PLATFORM="${DOTYARD_PLATFORM:-}" \
    DOTFILES_TOOL="${DOTYARD_TOOL:-}" DOTFILES_COMMAND="${DOTYARD_COMMAND:-}" \
    DOTFILES_THEME_SET="${DOTYARD_THEME_SET:-}" \
    DOTFILES_THEME_NO_RELOAD="${DOTYARD_THEME_NO_RELOAD:-}" "$@"
}

# Handles one line that a hook printed: keeps a next step, and shows the rest.
#   $1: the tool
#   $2: the line
handle_hook_output() {
  local tool="$1" line="$2" next_step
  if [[ $line == next:* ]]; then
    next_step="${line#next:}"
    next_step="${next_step# }"
    NEXT_STEPS+="$tool: $next_step"$'\n'
    write_to_log_file "INFO" "$tool: next step: $next_step"
    return 0
  fi
  SOMETHING_CHANGED=true
  if [[ $QUIET != true || $VERBOSE == true ]]; then
    show_held_messages
    printf '%s\n' "$line"
  fi
  write_to_log_file "INFO" "  $tool hook> $line"
}

# Runs the hooks of a tool: the general one, and then the personal one. When the
# general one fails, the personal one doesn't run.
#   $1: the tool
# Exit code: 1 when one of them failed.
run_tool_hooks() {
  run_hook "$1" GENERAL || return 1
  run_hook "$1" PERSONAL || return 1
}

# Runs one hook of a tool, when the tool has it and it is for this machine.
#   $1: the tool
#   $2: whose hook: GENERAL or PERSONAL
# Exit code: 1 when it failed, or when it can't run, after saying why.
run_hook() {
  local tool="$1" whose="$2" hook_path shown_path
  set_tool_hook "$tool" "$whose"
  hook_path="$HOOK_PATH"
  if [[ -z $hook_path ]]; then
    return 0
  fi
  shown_path="$(shorten_home_path "$hook_path")"
  if [[ $HOOK_STATE != runs ]]; then
    log debug "$tool: $shown_path doesn't run: $(explain_hook_state "$HOOK_STATE")"
    return 0
  fi
  if [[ $whose == GENERAL && $HOOK_SETTINGS_ARE_WRONG == true ]]; then
    log error "$tool: didn't run $shown_path: correct the mistakes in $(shorten_home_path "$DOTYARD_CONF_FILE") first. It may turn this hook off"
    return 1
  fi
  set_hook_problem "$whose" "$hook_path"
  if [[ -n $HOOK_PROBLEM ]]; then
    log error "$tool: didn't run $shown_path: $HOOK_PROBLEM"
    return 1
  fi
  if [[ $DRY_RUN == true ]] && ! hook_knows_dry_run "$hook_path"; then
    SOMETHING_CHANGED=true
    log info "dry run, would run: $shown_path (it doesn't know --dry-run, so what it would do isn't known)"
    return 0
  fi
  start_hook "$tool" "$hook_path"
}

# Starts a hook and handles what it prints.
#   $1: the tool
#   $2: the path of the hook
# Exit code: 1 when the hook failed.
start_hook() {
  local tool="$1" hook_path="$2" shown_path line exit_code_file exit_code
  local -a hook_command=("$hook_path")
  if [[ $hook_path == *.sh ]]; then
    hook_command=(bash "$hook_path")
  fi
  if [[ $DRY_RUN == true ]]; then
    hook_command+=(--dry-run)
  fi
  if [[ $VERBOSE == true ]]; then
    hook_command+=(--verbose)
  fi
  if [[ $FORCE == true ]]; then
    hook_command+=(--force)
  fi
  shown_path="$(shorten_home_path "$hook_path")"
  log debug "$tool: running ${hook_command[*]}"

  # The loop has to run in this process, because it changes variables. So the
  # hook runs inside < <(...), where its exit code gets lost. It goes through a
  # file instead. </dev/null: the hook can't read the input of a loop around it.
  exit_code_file="$(mktemp)"
  while IFS= read -r line || [[ -n $line ]]; do
    handle_hook_output "$tool" "$line"
  done < <(
    # The || part, because a hook that fails would stop this process at once,
    # before its exit code is in the file.
    exit_code=0
    DOTYARD_TOOL="$tool" DOTYARD_COMMAND="$COMMAND_NAME" PKG_MANAGER="$PKG_MANAGER" \
      run_with_old_variable_names "${hook_command[@]}" </dev/null 2>&1 || exit_code=$?
    echo "$exit_code" >"$exit_code_file"
  )
  exit_code="$(cat "$exit_code_file" 2>/dev/null)" || exit_code=1
  rm -f "$exit_code_file"
  if [[ ${exit_code:-1} != 0 ]]; then
    log error "$tool: $shown_path failed (exit ${exit_code:-?})"
    return 1
  fi
}
