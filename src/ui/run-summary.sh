# What is shown at the end of a run.
#
# print_run_summary lists what worked and what failed. print_next_steps lists what is left to
# do by hand.

# End-of-run summary when more than one tool was handled: only what
# changed, and what failed. Empty lines are left out; nothing to report
# means no summary.
print_run_summary() {
  local verb="$1" changed="$2" failed="$3"
  if [[ ${#SELECTED_TOOLS[@]} -le 1 || ( -z $changed && -z $failed ) ]]; then
    return 0
  fi
  print_result ""
  print_result "Summary:"
  if [[ -n $changed ]]; then
    if [[ $DRY_RUN == true ]]; then
      print_result "  Test: $changed"
    else
      print_result "  $verb: $changed"
    fi
  fi
  if [[ -n $failed ]]; then
    print_result "  failed: $failed"
  fi
}

# Things to do by hand, collected from the hooks and from tools with
# nothing to install here. Shown at the end of link, update and the
# interactive setup, even when the screen is quiet.
print_next_steps() {
  local line
  if [[ -z $NEXT_STEPS ]]; then
    return 0
  fi
  print_always ""
  print_always "Next steps:"
  while IFS= read -r line; do
    if [[ -n $line ]]; then
      print_always "  - $line"
    fi
  done <<<"$NEXT_STEPS"
}
