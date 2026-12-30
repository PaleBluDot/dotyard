# Runs a tool's hook, config/dotfiles/hooks/<tool>.sh in the dotfiles repo.
#
# A hook does what a package and links can't. link, update and the setup screen
# run it after the tool's package and links. It gets:
# - --dry-run, --verbose and --force, when dotyard got them;
# - in its environment: DOTYARD_REPO, DOTYARD_OS, DOTYARD_PLATFORM,
#   DOTYARD_TOOL, DOTYARD_COMMAND (link, update or setup) and PKG_MANAGER,
#   and the old DOTFILES_* names.
# It prints nothing when there was nothing to do. Anything it prints counts as a
# change, except a line "next: <text>": that is something for the user to do,
# and goes in the list at the end of the run.

# What the user has to do by hand, one per line: "tool: what to do".
NEXT_STEPS=""

# Runs a command with the variable names of the old dotfiles script, which the
# hooks in the dotfiles repo still read. Only that command gets them.
#   $@: the command and its arguments
# Exit code: the command's.
run_with_old_variable_names() {
  local old_command_name="${DOTYARD_COMMAND:-}"
  # The old script's name for the setup screen, which its hooks look for.
  if [[ $old_command_name == setup ]]; then
    old_command_name=interactive
  fi
  DOTFILES="$DOTYARD_REPO" DOTFILES_PLATFORM="${DOTYARD_PLATFORM:-}" \
    DOTFILES_TOOL="${DOTYARD_TOOL:-}" DOTFILES_COMMAND="$old_command_name" \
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

# Runs the hook of a tool, when it has one.
#   $1: the tool
# Exit code: 1 when the hook failed.
run_tool_hook() {
  local tool="$1" hook_path="$HOOKS_DIR/$1.sh" line exit_code_file exit_code
  local -a hook_flags=()
  if [[ -z $HOOKS_DIR || ! -f $hook_path ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    hook_flags+=(--dry-run)
  fi
  if [[ $VERBOSE == true ]]; then
    hook_flags+=(--verbose)
  fi
  if [[ $FORCE == true ]]; then
    hook_flags+=(--force)
  fi
  log debug "$tool: running hooks/$tool.sh ${hook_flags[*]:-}"

  # The loop has to run in this process, because it changes variables. So the
  # hook runs inside < <(...), where its exit code gets lost. It goes through a
  # file instead. </dev/null: the hook can't read the input of a loop around it.
  exit_code_file="$(mktemp)"
  while IFS= read -r line || [[ -n $line ]]; do
    handle_hook_output "$tool" "$line"
  done < <(
    DOTYARD_TOOL="$tool" DOTYARD_COMMAND="$COMMAND_NAME" PKG_MANAGER="$PKG_MANAGER" \
      run_with_old_variable_names bash "$hook_path" ${hook_flags[@]+"${hook_flags[@]}"} </dev/null 2>&1
    echo "$?" >"$exit_code_file"
  )
  exit_code="$(cat "$exit_code_file" 2>/dev/null)" || exit_code=1
  rm -f "$exit_code_file"
  if [[ ${exit_code:-1} != 0 ]]; then
    log error "$tool: hooks/$tool.sh failed (exit ${exit_code:-?})"
    return 1
  fi
}
