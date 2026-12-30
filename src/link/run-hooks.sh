# Runs a tool's hook, config/dotfiles/hooks/<tool>.sh in the dotfiles repo.
#
# What the hook prints is shown and logged. Its "next: ..." lines are kept for
# the list of next steps at the end of the run.

# Runs, when it exists, after the tool's package and links (link, update,
# interactive). Gets --dry-run, --verbose and --force as given to dotyard,
# and DOTYARD_REPO, DOTYARD_OS, DOTYARD_PLATFORM, DOTYARD_TOOL,
# DOTYARD_COMMAND (link, update or interactive) and PKG_MANAGER in its
# environment, plus the old names (see run_with_old_variable_names). Its output shows as it runs (and goes to
# the log; the interactive screen shows it with -v only). A line
# "next: <text>" goes to the Next steps list at the end instead. A hook
# prints nothing when there's nothing to do (link, update and the
# interactive setup run it on every pass; DOTYARD_COMMAND tells them
# apart); anything else it prints counts as a change. An exit code other
# than 0 = the tool failed.
NEXT_STEPS=""

# Run a hook from the dotfiles repo. Those hooks still read the DOTFILES_*
# names, so they are set for that one command only: dotyard itself never
# reads them, and nothing else sees them.
run_with_old_variable_names() {
  DOTFILES="$DOTYARD_REPO" DOTFILES_PLATFORM="${DOTYARD_PLATFORM:-}" \
    DOTFILES_TOOL="${DOTYARD_TOOL:-}" DOTFILES_COMMAND="${DOTYARD_COMMAND:-}" \
    DOTFILES_THEME_SET="${DOTYARD_THEME_SET:-}" \
    DOTFILES_THEME_NO_RELOAD="${DOTYARD_THEME_NO_RELOAD:-}" "$@"
}

run_tool_hook() {
  local tool="$1" hook="$HOOKS_DIR/$1.sh" line code_file code=0 printed=false
  local -a args=()
  if [[ -z $HOOKS_DIR || ! -f $hook ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then args+=(--dry-run); fi
  if [[ $VERBOSE == true ]]; then args+=(--verbose); fi
  if [[ $FORCE == true ]]; then args+=(--force); fi
  log debug "$tool: running hooks/$tool.sh ${args[*]:-}"
  code_file="$(mktemp)"
  # </dev/null: the hook can't eat input meant for a loop around it. The
  # exit code comes back through code_file (a < <(…) has no $?).
  while IFS= read -r line || [[ -n $line ]]; do
    case "$line" in
      next:*)
        line="${line#next:}"
        line="${line# }"
        NEXT_STEPS+="$tool: $line"$'\n'
        write_to_log_file "INFO" "$tool: next step: $line"
        ;;
      *)
        printed=true
        if [[ $QUIET != true || $VERBOSE == true ]]; then
          show_held_messages
          printf '%s\n' "$line"
        fi
        write_to_log_file "INFO" "  $tool hook> $line"
        ;;
    esac
  done < <(DOTYARD_TOOL="$tool" DOTYARD_COMMAND="$COMMAND_NAME" PKG_MANAGER="$PKG_MANAGER" run_with_old_variable_names bash "$hook" ${args[@]+"${args[@]}"} </dev/null 2>&1
    echo "$?" >"$code_file")
  code="$(cat "$code_file" 2>/dev/null)" || code=1
  rm -f "$code_file"
  if [[ $printed == true ]]; then
    SOMETHING_CHANGED=true
  fi
  if [[ ${code:-1} != 0 ]]; then
    log error "$tool: hooks/$tool.sh failed (exit ${code:-?})"
    return 1
  fi
}
