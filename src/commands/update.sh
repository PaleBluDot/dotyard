# The update command: brings this machine up to date with the dotfiles repo.
#
# It pulls the repo, runs the hooks, and shows what changed when the pull
# reached a new release.

# The release a commit is at: the latest v* tag it contains, or nothing.
print_release_tag() {
  git -C "$DOTYARD_REPO" describe --tags --abbrev=0 --match 'v*' "$1" 2>/dev/null || true
}

# What changed from one commit to another, for people: the feat, fix and
# perf commit titles (✨ feature, 🐞 fix, ⚡ faster), without the type,
# scope or PR number. At most 10 lines, then how many more.
print_changelog() {
  git -C "$DOTYARD_REPO" log --no-merges --format=%s "$1..$2" 2>/dev/null | awk '
    /^(feat|fix|perf)(\([^)]*\))?!?: / {
      type = $0; sub(/[(!:].*/, "", type)
      text = $0; sub(/^[^:]*: /, "", text); sub(/ \(#[0-9]+\)$/, "", text)
      icon = (type == "feat") ? "✨" : (type == "fix") ? "🐞" : "⚡"
      n++
      if (n <= 10) printf "  %s %s\n", icon, text
    }
    END { if (n > 10) printf "  … and %d more\n", n - 10 }'
}

# Fetch, show what's coming in, then pull --rebase --autostash. A dry run
# fetches (changes no files) and stops before pulling.
NEW_COMMITS_PULLED=false   # update: the pull brought new commits
COMMIT_BEFORE_PULL="" # update: the commit before the pull (for the summary)
pull_dotfiles_repo() {
  local upstream output incoming count
  if ! upstream="$(git -C "$DOTYARD_REPO" rev-parse --abbrev-ref '@{u}' 2>/dev/null)"; then
    log error "the current branch has no upstream to pull from; set one with: git -C \"$DOTYARD_REPO\" branch --set-upstream-to origin/<branch>"
    return 1
  fi

  log info "fetching $upstream"
  if ! output="$(git -C "$DOTYARD_REPO" fetch 2>&1)"; then
    log error "git fetch failed: $output"
    return 1
  fi
  if [[ -n $output ]]; then
    write_to_log_file "DEBUG" "  > $output"
  fi

  # HEAD..@{u} = commits on the upstream that aren't here yet.
  incoming="$(git -C "$DOTYARD_REPO" log --oneline 'HEAD..@{u}')"
  if [[ -z $incoming ]]; then
    log success "repo: up to date with $upstream"
    return 0
  fi
  COMMIT_BEFORE_PULL="$(git -C "$DOTYARD_REPO" rev-parse HEAD 2>/dev/null)" || COMMIT_BEFORE_PULL=""
  print_result "Incoming from $upstream:"
  while IFS= read -r output; do
    print_result "  $output"
  done <<<"$incoming"
  count="$(grep -c '' <<<"$incoming")"

  if [[ $DRY_RUN == true ]]; then
    log info "dry run: the installs and links below use manifest.yml as it is now; the pull may change it"
  fi
  if ! run_cmd git -C "$DOTYARD_REPO" pull --rebase --autostash; then
    log error "git pull failed. Check: git -C \"$DOTYARD_REPO\" status. If a rebase is in progress, fix the files, then git rebase --continue (or git rebase --abort to undo)."
    return 1
  fi
  NEW_COMMITS_PULLED=true
  if [[ $DRY_RUN != true ]]; then
    log success "repo: pulled $count commit(s) from $upstream"
  fi
}

# Pull the repo's latest changes, run the hooks of the tools in config.yml
# (DOTYARD_COMMAND=update: hooks that install from GitHub releases look
# for a newer one), then show what changed when the pull reached a new
# release. No installing and no relinking: that's dotyard link. Linked
# configs follow the pull on their own (they point into the repo).
cmd_update() {
  if ! command -v git >/dev/null 2>&1; then
    log error "git isn't installed; run: dotyard doctor"
    exit 1
  fi
  if [[ -z $DOTYARD_REPO ]] || ! git -C "$DOTYARD_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    log error "${DOTYARD_REPO:-the dotfiles repo} isn't a git repo; nothing to pull"
    exit 1
  fi
  if ! pull_dotfiles_repo; then
    exit 1
  fi
  # The pull may have changed manifest.yml or the hooks: read them again.
  require_manifest
  if [[ $NEW_COMMITS_PULLED == true && $DRY_RUN != true ]]; then
    reload_manifest
  fi
  local tool bad=""
  choose_tools update
  for tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
    if ! run_tool_hook "$tool"; then
      bad="${bad:+$bad, }$tool"
    fi
  done
  if [[ -n $bad ]]; then
    log error "update: hooks failed: $bad"
  fi
  # Without Omarchy: re-render the theme when a pulled template changed.
  render_theme_if_changed
  print_next_steps
  print_new_release
  if [[ -n $bad ]]; then
    exit 1
  fi
}

# After a pull to a new release: "dotfiles vOLD → vNEW" and what changed,
# like oh-my-zsh after its update.
print_new_release() {
  local old new
  if [[ $NEW_COMMITS_PULLED != true || $DRY_RUN == true || -z ${COMMIT_BEFORE_PULL:-} ]]; then
    return 0
  fi
  old="$(print_release_tag "$COMMIT_BEFORE_PULL")"
  new="$(print_release_tag HEAD)"
  if [[ -z $new || $new == "$old" ]]; then
    return 0
  fi
  print_always ""
  print_always "dotfiles ${old:-?} → $new"
  print_changelog "$COMMIT_BEFORE_PULL" HEAD
}
