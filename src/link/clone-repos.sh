# Clones the git repos a tool lists under clone:, and removes them on unlink.

# Clone one repo from a tool's clone: list if it isn't there yet. An
# existing clone is never touched (oh-my-zsh updates itself). Returns 1
# when the dest is in the way or the clone fails.
clone_repo() {
  local tool="$1" repo="$2" dest="$3"
  local dest_path="$HOME/$3" shown="~/$3"
  if [[ -z $repo || -z $dest ]]; then
    log error "$tool: a clone: entry needs both repo and dest"
    return 1
  fi
  if [[ -d $dest_path/.git ]]; then
    log success "$tool: already cloned: $shown"
    return 0
  fi
  if [[ -e $dest_path && -n $(ls -A "$dest_path" 2>/dev/null) ]]; then
    log warn "$tool: $shown exists but isn't a git clone; left it alone"
    return 1
  fi
  # Inside the repo (through a linked folder) the clone must be gitignored,
  # or it would show up as a nested repo in git status.
  if [[ $DRY_RUN != true ]] && is_inside_dotfiles_repo "$(dirname "$dest_path")" &&
    ! git -C "$DOTYARD_REPO" check-ignore -q "$(resolve_symlinks "$(dirname "$dest_path")")/$(basename "$dest_path")" 2>/dev/null; then
    log warn "$tool: $shown is inside the repo but not gitignored; add it to .gitignore"
  fi
  if ! command -v git >/dev/null 2>&1; then
    log error "$tool: git is needed to clone $repo; run: dotyard doctor"
    return 1
  fi
  SOMETHING_CHANGED=true
  log info "$tool: cloning $repo into $shown"
  if ! run_cmd git clone --depth 1 "$repo" "$dest_path"; then
    log error "$tool: cloning $repo failed"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: cloned $shown"
  fi
}

# Remove a tool's clones (unlink, wipe). Only real git clones of the repo
# manifest.yml names are removed; anything else at that path is left alone.
# A clone inside the repo (through an old folder link) goes only when git
# ignores it. Run before the links come out: an old folder link is how the
# clone is reached.
remove_tool_clones() {
  local tool="$1" repo dest path shown url ok=true i
  local -a pairs=()
  while IFS= read -r repo; do
    pairs+=("$repo")
  done < <(list_tool_clones "$tool")
  # Last clone first: plugins before the clone they sit in.
  for ((i = ${#pairs[@]} - 1; i >= 0; i--)); do
    IFS=$'\t' read -r repo dest <<<"${pairs[i]}"
    path="$HOME/$dest"
    shown="$(shorten_home_path "$path")"
    [[ -d $path/.git ]] || continue
    url="$(git -C "$path" remote get-url origin 2>/dev/null || true)"
    if [[ ${url%.git} != "${repo%.git}" ]]; then
      log warn "$tool: $shown is a clone of ${url:-something else}, not $repo; left it alone"
      ok=false
      continue
    fi
    if is_inside_dotfiles_repo "$path" && ! git -C "$DOTYARD_REPO" check-ignore -q "$(resolve_symlinks "$path")" 2>/dev/null; then
      log warn "$tool: $shown is inside the repo and not gitignored; left it alone"
      ok=false
      continue
    fi
    SOMETHING_CHANGED=true
    run_cmd rm -rf "$path"
    if [[ $DRY_RUN != true ]]; then
      log success "$tool: removed the clone $shown"
    fi
  done
  [[ $ok == true ]]
}
