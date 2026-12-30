# The update command: gets the newest dotfiles repo and runs the hooks.
#
# It doesn't install or link anything: that is dotyard link. Configs that are
# linked are up to date as soon as the repo is.

# true once this run has pulled new commits.
NEW_COMMITS_PULLED=false

# The commit the repo was at before the pull. Empty when nothing was pulled.
COMMIT_BEFORE_PULL=""

# Prints the newest release tag that a commit has. Nothing when there is none.
#   $1: the commit
print_release_tag() {
  git -C "$DOTYARD_REPO" describe --tags --abbrev=0 --match 'v*' "$1" 2>/dev/null || true
}

# Prints what changed between two commits, for users: the titles of commits that
# start with feat, fix or perf. At most 10, and then how many more there are.
#   $1: the old commit
#   $2: the new commit
print_changelog() {
  git -C "$DOTYARD_REPO" log --no-merges --format=%s "$1..$2" 2>/dev/null | awk '
    # Titles such as: feat(shell): add an alias (#12)
    /^(feat|fix|perf)(\([^)]*\))?!?: / {
      type = $0
      sub(/[(!:].*/, "", type)
      title = $0
      sub(/^[^:]*: /, "", title)
      sub(/ \(#[0-9]+\)$/, "", title)
      icon = "⚡"
      if (type == "feat") icon = "✨"
      if (type == "fix") icon = "🐞"
      count++
      if (count <= 10) printf "  %s %s\n", icon, title
    }
    END { if (count > 10) printf "  … and %d more\n", count - 10 }'
}

# Shows the version and the changes when the pull brought a new release.
print_new_release() {
  local old_release new_release changelog
  if [[ $NEW_COMMITS_PULLED != true || $DRY_RUN == true || -z $COMMIT_BEFORE_PULL ]]; then
    return 0
  fi
  old_release="$(print_release_tag "$COMMIT_BEFORE_PULL")"
  new_release="$(print_release_tag HEAD)"
  if [[ -z $new_release || $new_release == "$old_release" ]]; then
    return 0
  fi
  print_always ""
  print_always "dotfiles repo: ${old_release:-?} → $new_release"
  changelog="$(print_changelog "$COMMIT_BEFORE_PULL" HEAD)"
  if [[ -n $changelog ]]; then
    print_always "$changelog"
  fi
}

# Gets the newest commits of the dotfiles repo and shows them. A dry run also
# fetches, because that changes no files, but it doesn't pull.
# Exit code: 1 when it failed.
pull_dotfiles_repo() {
  # The branch to pull from, such as origin/main. @{u} is git's name for it.
  local remote_branch fetch_output new_commits commit_line commit_count
  if ! remote_branch="$(git -C "$DOTYARD_REPO" rev-parse --abbrev-ref '@{u}' 2>/dev/null)"; then
    log error "the current branch has no upstream to pull from; set one with: git -C \"$DOTYARD_REPO\" branch --set-upstream-to origin/<branch>"
    return 1
  fi

  log info "fetching $remote_branch"
  if ! fetch_output="$(git -C "$DOTYARD_REPO" fetch 2>&1)"; then
    log error "git fetch failed"
    # Not in the message above: that also goes to the system's journal, and git's
    # own words can have private names and addresses. A login or a token in an
    # address doesn't show here either, as in the log file.
    set_message_without_passwords "$fetch_output"
    printf '%s\n' "$MESSAGE_WITHOUT_PASSWORDS" >&2
    write_to_log_file "DEBUG" "  > $fetch_output"
    return 1
  fi
  if [[ -n $fetch_output ]]; then
    write_to_log_file "DEBUG" "  > $fetch_output"
  fi

  # The commits that are on the remote branch and not here.
  new_commits="$(git -C "$DOTYARD_REPO" log --oneline 'HEAD..@{u}')"
  if [[ -z $new_commits ]]; then
    log unchanged "repo: up to date with $remote_branch"
    return 0
  fi
  COMMIT_BEFORE_PULL="$(git -C "$DOTYARD_REPO" rev-parse HEAD 2>/dev/null)" || COMMIT_BEFORE_PULL=""
  print_result "Incoming from $remote_branch:"
  while IFS= read -r commit_line; do
    print_result "  $commit_line"
  done <<<"$new_commits"
  commit_count="$(grep -c '' <<<"$new_commits")"

  if [[ $DRY_RUN == true ]]; then
    log info "dry run: the hooks below are the ones the repo has now; the pull may change it"
  fi
  if ! put_away_tools_archived_elsewhere; then
    log error "didn't pull; correct what is above and run dotyard update again"
    return 1
  fi
  # The same as git pull --rebase, but the fetch is done already. A second one could
  # print an address with a login in it. --autostash puts changes that aren't committed
  # aside, and back after it. --fork-point, which pull uses too, doesn't bring back
  # commits that were taken off the remote branch.
  if ! run_cmd git -C "$DOTYARD_REPO" rebase --autostash --fork-point '@{u}'; then
    log error "git couldn't put your repo on top of $remote_branch. Check: git -C \"$DOTYARD_REPO\" status. If a rebase is in progress, fix the files, then git rebase --continue (or git rebase --abort to undo)."
    show_archived_folders_in_the_way
    return 1
  fi
  NEW_COMMITS_PULLED=true
  if [[ $DRY_RUN != true ]]; then
    log success "repo: pulled $commit_count commit(s) from $remote_branch"
  fi
}

# Runs dotyard update.
# Exit code: 1 when the pull or a hook failed.
cmd_update() {
  local tool failed_tools=""
  if ! command -v git >/dev/null 2>&1; then
    log error "git isn't installed; run: dotyard doctor"
    exit 1
  fi
  require_dotfiles_repo
  if ! git -C "$DOTYARD_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    log error "$DOTYARD_REPO isn't a git repo; nothing to pull"
    exit 1
  fi
  # Runs in the background, next to the pull.
  start_new_version_check
  pull_dotfiles_repo || exit 1

  require_manifest
  if [[ $NEW_COMMITS_PULLED == true && $DRY_RUN != true ]]; then
    # The pull may have changed the tools or the hooks.
    reload_manifest
  fi
  # The hooks see that the command is update. Some then look for a newer version
  # of a program that they installed.
  choose_tools update
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    if ! run_tool_hook "$tool"; then
      failed_tools="${failed_tools:+$failed_tools, }$tool"
    fi
  done
  if [[ -n $failed_tools ]]; then
    log error "update: hooks failed: $failed_tools"
  fi

  render_theme_if_changed
  print_next_steps
  print_new_release
  announce_new_version
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}
