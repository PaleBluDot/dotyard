# The step of the setup screen for the user's own repos, from [[repos]] in dotyard.conf:
# its lines in the summary, and the work. There is no question: the user wrote the list.
#
# link/clone-own-repos.sh clones them.

# The repos that aren't there yet, the folders where something else is, and the clones that
# aren't complete, one line of text for each. Set by add_own_repos_to_plan.
PLAN_REPOS_TO_CLONE=""
PLAN_REPOS_IN_THE_WAY=""
PLAN_REPOS_INCOMPLETE=""

# Puts the repos in the lines of the summary where they belong.
add_own_repos_to_plan() {
  local address destination shown_folder
  PLAN_REPOS_TO_CLONE=""
  PLAN_REPOS_IN_THE_WAY=""
  PLAN_REPOS_INCOMPLETE=""
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    if [[ -z $address ]]; then
      continue
    fi
    expand_home_folder "$destination"
    shown_folder="$(shorten_home_path "$FULL_PATH")"
    set_own_repo_state "$address" "$FULL_PATH"
    case "$OWN_REPO_STATE" in
      absent) PLAN_REPOS_TO_CLONE+="$address -> $shown_folder"$'\n' ;;
      in-the-way) PLAN_REPOS_IN_THE_WAY+="$shown_folder (something else than $address)"$'\n' ;;
      incomplete) PLAN_REPOS_INCOMPLETE+="$shown_folder ($address)"$'\n' ;;
    esac
  done <<<"$OWN_REPOS"
}

# Prints the lines about the repos in the summary.
print_own_repo_plan() {
  print_setup_plan_paths "clone your repos" "$PLAN_REPOS_TO_CLONE"
  print_own_repos_left_alone
}

# Prints the folders where something else is, and the clones that aren't complete. Setup
# can't repair them: there can be work of the user in it. So they are also shown when there
# is nothing else to do.
print_own_repos_left_alone() {
  print_setup_plan_paths "in the way, so not cloned" "$PLAN_REPOS_IN_THE_WAY"
  print_setup_plan_paths "not complete, see dotyard doctor" "$PLAN_REPOS_INCOMPLETE"
}

# Clones the repos in the summary, and shows how it went.
apply_own_repos() {
  local address destination
  if [[ -z $PLAN_REPOS_TO_CLONE ]]; then
    return 0
  fi
  if [[ $DRY_RUN != true ]]; then
    print_always "  Cloning your repos, this can take a few minutes"
  fi
  clone_own_repos
  if [[ -n $FAILED_OWN_REPOS ]]; then
    remember_failed_tool "$FAILED_OWN_REPOS"
  fi
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    expand_home_folder "$destination"
    # Only the ones that were in the summary.
    if [[ -z $address || $'\n'$PLAN_REPOS_TO_CLONE != *$'\n'"$address -> $(shorten_home_path "$FULL_PATH")"$'\n'* ]]; then
      continue
    fi
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: clone $address"
    else
      # After a network problem, the repos after that one weren't tried, and they aren't in
      # FAILED_OWN_REPOS. So look at what is there. A clone that failed can be incomplete.
      set_own_repo_state "$address" "$FULL_PATH"
      if [[ $OWN_REPO_STATE != cloned ]]; then
        continue
      fi
      print_always "  repo $address: cloned into $(shorten_home_path "$FULL_PATH")"
    fi
    SET_UP_TOOLS+="${SET_UP_TOOLS:+, }repo $address"
  done <<<"$OWN_REPOS"
}
