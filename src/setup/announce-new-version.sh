# Tells the user about a new dotyard, at most once a day.
#
# dotyard update uses this. It asks GitHub in the background and never waits for
# the answer: when that comes too late for this run, the next one shows it. No
# problem here is ever shown or stops the run. The setting check_for_updates
# turns it off when it is false.

# The day GitHub was last asked, such as 2026-12-30.
readonly VERSION_CHECK_DAY_FILE="$LOG_DIR/version-check-day"

# GitHub's answer, such as 1.2.3. Gone once the user has been told.
readonly FOUND_VERSION_FILE="$LOG_DIR/version-check-answer"

# true when this run may tell the user about a new dotyard. Set by
# start_new_version_check.
MAY_ANNOUNCE_NEW_VERSION=false

# Says whether to look for a new dotyard. Not in a dry run, which changes
# nothing, and not in a clone, whose user works on dotyard.
new_version_check_is_on() {
  [[ $DRY_RUN != true && $(print_setting check_for_updates) != false && $(print_installation_kind) != clone ]]
}

# Decides what this run does about a new dotyard. An answer that is still waiting
# is shown by announce_new_version, at the end of the run. Otherwise this asks
# GitHub for the latest version in the background, once a day.
start_new_version_check() {
  local today
  if ! new_version_check_is_on; then
    return 0
  fi
  MAY_ANNOUNCE_NEW_VERSION=true
  today="$(date +%Y-%m-%d)"
  if [[ $(cat "$VERSION_CHECK_DAY_FILE" 2>/dev/null || true) == "$today" ]]; then
    return 0
  fi
  # Saved before asking, so a day without internet doesn't ask on every run.
  # When it can't be saved, don't ask at all: that would be every run too.
  if ! { echo "$today" >"$VERSION_CHECK_DAY_FILE"; } 2>/dev/null; then
    return 0
  fi
  # A waiting answer counts as today's. Asking too would tell the user twice.
  if [[ -f $FOUND_VERSION_FILE ]]; then
    return 0
  fi
  (
    # No errors in the log about something the user didn't ask for.
    LOG_FILE=""
    if set_latest_version; then
      # Written to another file first, so nobody reads half an answer.
      echo "$LATEST_VERSION" >"$FOUND_VERSION_FILE.unfinished"
      mv "$FOUND_VERSION_FILE.unfinished" "$FOUND_VERSION_FILE"
    fi
  ) </dev/null >/dev/null 2>&1 &
}

# Says that there is a newer dotyard, when GitHub's answer is there and says so.
# Call start_new_version_check first.
announce_new_version() {
  local found_version installed_version
  if [[ $MAY_ANNOUNCE_NEW_VERSION != true || ! -f $FOUND_VERSION_FILE ]]; then
    return 0
  fi
  found_version="$(cat "$FOUND_VERSION_FILE" 2>/dev/null)" || return 0
  # Without its answer, the next run of today says nothing.
  rm -f "$FOUND_VERSION_FILE" 2>/dev/null || return 0
  installed_version="$(print_dotyard_version)"
  if [[ $found_version =~ $RELEASE_VERSION_PATTERN ]] && is_newer_version "$found_version" "$installed_version"; then
    print_always ""
    print_always "dotyard $found_version is out (this is $installed_version). Update with: $(print_update_command)"
  fi
}
