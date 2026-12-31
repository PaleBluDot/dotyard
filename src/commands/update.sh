# The update command: gets the newest dotfiles repo, runs the hooks, and brings the fonts
# and the user's own repos up to the lists in dotyard.conf.
#
# It doesn't install or link tools: that is dotyard link. Configs that are
# linked are up to date as soon as the repo is.

# true once this run has pulled new commits.
NEW_COMMITS_PULLED=false

# The commit the repo was at before the pull. Empty when nothing was pulled.
COMMIT_BEFORE_PULL=""

# Prints the newest release tag that a commit has. Nothing when there is none.
#   $1: the commit
print_release_tag() {
  safe_git -C "$DOTYARD_REPO" describe --tags --abbrev=0 --match 'v*' "$1" 2>/dev/null || true
}

# Prints what changed between two commits, for users: the titles of commits that
# start with feat, fix or perf. At most 10, and then how many more there are.
#   $1: the old commit
#   $2: the new commit
print_changelog() {
  safe_git -C "$DOTYARD_REPO" log --no-merges --format=%s "$1..$2" 2>/dev/null | awk '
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
    print_always_lines "$changelog"
  fi
}

# Prints the commit of the newest git stash. Nothing when there is none.
print_newest_stash() {
  safe_git -C "$DOTYARD_REPO" rev-parse --quiet --verify refs/stash || true
}

# Says that the changes that weren't committed don't fit the new commits, in which files,
# and how to go on.
#   $1: how many commits were pulled
#   $2: the branch they came from
show_conflict_with_own_changes() {
  local files_with_conflicts
  log error "repo: pulled $1 commit(s) from $2, but your uncommitted changes don't fit them. They are safe in git stash. Files with a conflict:"
  # Files that git couldn't put together, each on up to three lines with the name after
  # a tab. Not with git diff: that can run a filter from the git config.
  files_with_conflicts="$(safe_git -C "$DOTYARD_REPO" ls-files --unmerged | cut -f 2- | sort -u)" || files_with_conflicts=""
  show_file_names "${files_with_conflicts:-none that git can name; see git status}"
  log error "correct the lines between <<<<<<< and >>>>>>> in them, then run: git -C \"$DOTYARD_REPO\" add <file>, git -C \"$DOTYARD_REPO\" stash drop, and dotyard update"
}

# Says whether a git rebase in the dotfiles repo isn't finished, such as after a
# conflict in an earlier update.
rebase_is_in_progress() {
  local git_folder
  git_folder="$(safe_git -C "$DOTYARD_REPO" rev-parse --absolute-git-dir)" || return 1
  # git has two ways to rebase. The second one shares its folder with git am, which
  # doesn't make the file rebasing.
  [[ -d $git_folder/rebase-merge || -f $git_folder/rebase-apply/rebasing ]]
}

# Gets the newest commits of the dotfiles repo and shows them. A dry run also
# fetches, because that changes no files, but it doesn't pull.
# Exit code: 1 when it failed.
pull_dotfiles_repo() {
  # The branch to pull from, such as origin/main. @{u} is git's name for it.
  local remote_branch fetch_output output_line new_commits commit_line commit_count stash_before
  # During a rebase git is on no branch, so the next check would blame the upstream.
  if rebase_is_in_progress; then
    log error "a git rebase is in progress in your repo, so nothing was pulled. Correct the files that git -C \"$DOTYARD_REPO\" status names and git add them, then run: git -C \"$DOTYARD_REPO\" rebase --continue. Or undo it with: git -C \"$DOTYARD_REPO\" rebase --abort"
    return 1
  fi
  if ! remote_branch="$(safe_git -C "$DOTYARD_REPO" rev-parse --abbrev-ref '@{u}' 2>/dev/null)"; then
    # As after dotyard init without an address.
    if [[ -z $(safe_git -C "$DOTYARD_REPO" remote) ]]; then
      log error "your dotfiles repo is only on this computer, so there is nothing to pull. To put it online, make an empty repo there, then run: git -C \"$DOTYARD_REPO\" remote add origin <address>, and git -C \"$DOTYARD_REPO\" push -u origin HEAD"
      return 1
    fi
    log error "the current branch has no upstream to pull from, or that branch is gone; set one with: git -C \"$DOTYARD_REPO\" branch --set-upstream-to origin/<branch>"
    return 1
  fi

  log info "fetching $remote_branch"
  if ! fetch_output="$(safe_git -C "$DOTYARD_REPO" fetch 2>&1)"; then
    log error "git fetch failed"
    # Not in the message above: that also goes to the system's journal, and git's
    # own words can have private names and addresses. A login or a token in an
    # address doesn't show here either, as in the log file.
    while IFS= read -r output_line; do
      show_and_log_output_line "$output_line"
    done <<<"$fetch_output" >&2
    return 1
  fi
  if [[ -n $fetch_output ]]; then
    write_to_log_file "DEBUG" "  > $fetch_output"
  fi

  # git keeps an old copy of a branch that was deleted on the server, so the check above
  # doesn't see that. git writes what it fetched in FETCH_HEAD, and marks every branch
  # but the upstream with not-for-merge.
  if ! grep -qv not-for-merge "$(safe_git -C "$DOTYARD_REPO" rev-parse --absolute-git-dir)/FETCH_HEAD"; then
    log error "$remote_branch is gone from the server, so there is nothing to pull from; choose another branch with: git -C \"$DOTYARD_REPO\" branch --set-upstream-to origin/<branch>"
    return 1
  fi

  # The commits that are on the remote branch and not here.
  if ! new_commits="$(safe_git -C "$DOTYARD_REPO" log --oneline 'HEAD..@{u}')"; then
    log error "git couldn't compare your repo with $remote_branch, so nothing was pulled. Check: git -C \"$DOTYARD_REPO\" status"
    return 1
  fi
  if [[ -z $new_commits ]]; then
    log unchanged "repo: up to date with $remote_branch"
    return 0
  fi
  COMMIT_BEFORE_PULL="$(safe_git -C "$DOTYARD_REPO" rev-parse HEAD 2>/dev/null)" || COMMIT_BEFORE_PULL=""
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
  stash_before="$(print_newest_stash)"
  # The same as git pull --rebase, but the fetch is done already. A second one could
  # print an address with a login in it. --autostash puts changes that aren't committed
  # aside, and back after it. --fork-point, which pull uses too, doesn't bring back
  # commits that were taken off the remote branch.
  if ! run_cmd safe_git -C "$DOTYARD_REPO" rebase --autostash --fork-point '@{u}'; then
    log error "git couldn't put your repo on top of $remote_branch. Check: git -C \"$DOTYARD_REPO\" status. If a rebase is in progress, fix the files, then git rebase --continue (or git rebase --abort to undo)."
    show_archived_folders_in_the_way
    return 1
  fi
  # git ends without an error when it can't put those changes back. It then leaves them
  # in the stash.
  if [[ $(print_newest_stash) != "$stash_before" ]]; then
    show_conflict_with_own_changes "$commit_count" "$remote_branch"
    return 1
  fi
  NEW_COMMITS_PULLED=true
  if [[ $DRY_RUN != true ]]; then
    log success "repo: pulled $commit_count commit(s) from $remote_branch"
  fi
}

# Runs dotyard update.
# Exit code: 1 when the pull, a hook, a font or a repo failed.
cmd_update() {
  local tool failed_tools=""
  if ! command -v git >/dev/null 2>&1; then
    log error "git isn't installed; run: dotyard doctor fix"
    exit 1
  fi
  require_dotfiles_repo
  if ! safe_git -C "$DOTYARD_REPO" rev-parse --git-dir >/dev/null 2>&1; then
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
  install_fonts
  clone_own_repos
  # Only the tools: a font or a repo can have the same name as a tool.
  run_last_hooks "$failed_tools"
  if [[ -n $FAILED_FONTS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_FONTS"
  fi
  if [[ -n $FAILED_OWN_REPOS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_OWN_REPOS"
  fi
  if [[ -n $FAILED_LAST_HOOKS ]]; then
    failed_tools="${failed_tools:+$failed_tools, }$FAILED_LAST_HOOKS"
  fi
  if [[ -n $failed_tools ]]; then
    log error "update: failed: $failed_tools"
  fi

  print_next_steps
  print_new_release
  announce_new_version
  if [[ -n $failed_tools ]]; then
    exit 1
  fi
}
