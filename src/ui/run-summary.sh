# What is shown at the end of a run.
#
# _summary lists what worked and what failed. _next_steps lists what is left to
# do by hand.

# End-of-run summary when more than one tool was handled: only what
# changed, and what failed. Empty lines are left out; nothing to report
# means no summary.
_summary() {
  local verb="$1" changed="$2" failed="$3"
  if [[ ${#TOOLS[@]} -le 1 || ( -z $changed && -z $failed ) ]]; then
    return 0
  fi
  out ""
  out "Summary:"
  if [[ -n $changed ]]; then
    if [[ $DRY_RUN == true ]]; then
      out "  Test: $changed"
    else
      out "  $verb: $changed"
    fi
  fi
  if [[ -n $failed ]]; then
    out "  failed: $failed"
  fi
}

# Things to do by hand, collected from the hooks and from tools with
# nothing to install here. Shown at the end of link, update and the
# interactive setup, even when the screen is quiet.
_next_steps() {
  local line
  if [[ -z $NEXT_STEPS ]]; then
    return 0
  fi
  ui ""
  ui "Next steps:"
  while IFS= read -r line; do
    if [[ -n $line ]]; then
      ui "  - $line"
    fi
  done <<<"$NEXT_STEPS"
}
