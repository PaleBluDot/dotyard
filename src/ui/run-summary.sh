# Shows the end of a run: what was done, what failed, and what is left to do.

# Shows which tools were changed and which failed. Shows nothing for a run with
# one tool, or when nothing happened.
#   $1: what was done, such as linked
#   $2: the tools it was done for, with commas between
#   $3: the tools that failed, with commas between
print_run_summary() {
  local action_done="$1" changed_tools="$2" failed_tools="$3"
  if [[ ${#SELECTED_TOOLS[@]} -le 1 ]]; then
    return 0
  fi
  if [[ -z $changed_tools && -z $failed_tools ]]; then
    return 0
  fi
  print_result ""
  print_result "Summary:"
  if [[ -n $changed_tools && $DRY_RUN == true ]]; then
    print_result "  Test: $changed_tools"
  elif [[ -n $changed_tools ]]; then
    print_result "  $action_done: $changed_tools"
  fi
  if [[ -n $failed_tools ]]; then
    print_result "  failed: $failed_tools"
  fi
}

# Shows what the user has to do by hand. The hooks and other steps collected
# that in NEXT_STEPS during the run.
print_next_steps() {
  local next_step
  if [[ -z $NEXT_STEPS ]]; then
    return 0
  fi
  print_always ""
  print_always "Next steps:"
  while IFS= read -r next_step; do
    if [[ -n $next_step ]]; then
      print_always "  - $next_step"
    fi
  done <<<"$NEXT_STEPS"
}
