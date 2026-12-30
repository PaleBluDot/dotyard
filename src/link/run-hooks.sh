# Runs the hook of a tool, a script of the user in ~/.config/dotyard/hooks/.
# config/find-hooks.sh finds it, and check-hook-file.sh decides whether it may run.
#
# A hook does what a package and links can't. link, update and the setup screen
# run it after the tool's package and links. A hook with the line "# run: last" at
# its top runs after all tools instead: see run_last_hooks. docs/hooks.md is the
# interface for people who write one. A hook gets:
# - --dry-run, --verbose and --force, when dotyard got them;
# - in its environment: DOTYARD_REPO, DOTYARD_PLATFORM, DOTYARD_TOOL,
#   DOTYARD_COMMAND (link, add, update or setup) and PKG_MANAGER, and the old
#   DOTFILES_* names.
# It prints nothing when there was nothing to do. Anything it prints counts as a
# change, except a line "next: <text>": that is something for the user to do,
# and goes in the list at the end of the run.

# What the user has to do by hand, one per line: "tool: what to do".
NEXT_STEPS=""

# How the hooks with "# run: last" went. Set by run_last_hooks. Both have commas
# between the tools.
CHANGED_LAST_HOOKS=""   # where the hook changed something: "one (its hook), two (its hook)"
FAILED_LAST_HOOKS=""    # where it failed, or may not run: "one, two"

# Runs a command with the variable names of the old dotfiles script, which the
# user's own hooks may still read. Only that command gets them.
#   $@: the command and its arguments
# Exit code: the command's.
run_with_old_variable_names() {
  local old_command_name="${DOTYARD_COMMAND:-}"
  # The old script's name for the setup screen, which its hooks look for.
  if [[ $old_command_name == setup ]]; then
    old_command_name=interactive
  fi
  DOTFILES="$DOTYARD_REPO" DOTFILES_PLATFORM="${DOTYARD_PLATFORM:-}" \
    DOTFILES_TOOL="${DOTYARD_TOOL:-}" DOTFILES_COMMAND="$old_command_name" "$@"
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

# Says whether the hook of a tool waits until all tools are done: when it has the
# line "# run: last" at its top.
#   $1: the tool, which has a hook
hook_runs_last() {
  set_tool_hook "$1"
  set_hook_header_value run "$HOOK_PATH" && [[ $HOOK_HEADER_VALUE == last ]]
}

# Runs the hook of a tool, when it has one for this platform. A hook that runs last
# is left to run_last_hooks.
#   $1: the tool
# Exit code: 1 when it failed, or when it may not run, after saying why.
run_tool_hook() {
  if ! tool_has_hook "$1"; then
    return 0
  fi
  if hook_runs_last "$1"; then
    log debug "$1: its hook runs after all tools"
    return 0
  fi
  check_and_run_hook "$1"
}

# Runs the hooks with "# run: last" of the tools in dotyard.conf, in the order of
# their names. link, add, update and the setup screen call this once, after their last
# tool. It also runs them when only other tools were named: a hook that runs last is
# about all tools, and one of those can be new.
# Sets: CHANGED_LAST_HOOKS and FAILED_LAST_HOOKS.
#   $1: the tools that failed in this run, with commas between. Their hook doesn't run,
#       as when a hook comes right after its own tool.
run_last_hooks() {
  local failed_tools="${1//,/}" tool
  CHANGED_LAST_HOOKS=""
  FAILED_LAST_HOOKS=""
  while IFS= read -r tool; do
    if [[ -z $tool ]] || list_has_word "$failed_tools" "$tool" ||
      ! tool_has_hook "$tool" || ! hook_runs_last "$tool"; then
      continue
    fi
    SOMETHING_CHANGED=false
    # For the message after Ctrl-C.
    WORK_IN_PROGRESS="the hook of $tool"
    if ! check_and_run_hook "$tool"; then
      FAILED_LAST_HOOKS+="${FAILED_LAST_HOOKS:+, }$tool"
    elif [[ $SOMETHING_CHANGED == true ]]; then
      CHANGED_LAST_HOOKS+="${CHANGED_LAST_HOOKS:+, }$tool (its hook)"
    fi
  done <<<"$(list_config_tools)"
  WORK_IN_PROGRESS=""
}

# Runs the hook of a tool, when it may run. In a dry run, only a hook that knows
# --dry-run is started.
#   $1: the tool, which has a hook for this platform
# Exit code: 1 when it failed, or when it may not run, after saying why.
check_and_run_hook() {
  local tool="$1" hook_path shown_path
  set_tool_hook "$tool"
  hook_path="$HOOK_PATH"
  shown_path="$(shorten_home_path "$hook_path")"
  check_hook_can_run "$hook_path"
  if [[ -n $HOOK_PROBLEM ]]; then
    log error "$tool: didn't run $shown_path: $HOOK_PROBLEM"
    return 1
  fi
  if [[ $DRY_RUN == true ]] && ! hook_knows_dry_run "$REAL_HOOK_PATH"; then
    SOMETHING_CHANGED=true
    log info "dry run, would run: $shown_path (it has no \"# dry-run: yes\" line, so what it would do isn't known)"
    return 0
  fi
  start_hook "$tool" "$hook_path" "$REAL_HOOK_PATH"
}

# Starts a hook and handles what it prints.
#   $1: the tool
#   $2: the path of the hook, for its name and for messages
#   $3: its real path, which was checked and is what runs
# Exit code: 1 when the hook failed.
start_hook() {
  local tool="$1" hook_path="$2" real_hook_path="$3" shown_path line exit_code_file exit_code
  local -a hook_command=("$real_hook_path")
  if [[ $hook_path == *.sh ]]; then
    hook_command=(bash "$real_hook_path")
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
