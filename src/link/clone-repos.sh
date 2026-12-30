# Clones the git repos a tool has in its [[clone]] section, and removes them on unlink.

# Says whether git ignores a path in the dotfiles repo.
#   $1: the real path, without links in it
git_ignores_path() {
  safe_git -C "$DOTYARD_REPO" check-ignore -q "$1" 2>/dev/null
}

# Clones a repo when it isn't there yet. A clone that is there is never changed.
#   $1: the tool
#   $2: the URL of the repo
#   $3: the destination, a path in the home folder
# Exit code: 1 when the clone isn't there afterwards.
clone_repo() {
  local tool="$1" repo="$2" destination="$3" real_clone_path
  local clone_path="$HOME/$3" shown_clone="~/$3"
  if [[ -z $repo || -z $destination ]]; then
    log error "$tool: a line in [[clone]] needs both a repo and a destination"
    return 1
  fi
  if [[ -d $clone_path/.git ]]; then
    log unchanged "$tool: already cloned: $shown_clone"
    return 0
  fi
  if [[ -e $clone_path && -n $(ls -A "$clone_path" 2>/dev/null) ]]; then
    log warn "$tool: $shown_clone exists but isn't a git clone; left it alone"
    return 1
  fi
  # Through a linked folder, the clone can end up in the dotfiles repo. git
  # should ignore it there, or it shows up as a change.
  real_clone_path="$(resolve_symlinks "$(dirname "$clone_path")")/$(basename "$clone_path")"
  if [[ $DRY_RUN != true ]] && is_inside_dotfiles_repo "$(dirname "$clone_path")" &&
    ! git_ignores_path "$real_clone_path"; then
    log warn "$tool: $shown_clone is inside the repo but not gitignored; add it to .gitignore"
  fi
  if ! command -v git >/dev/null 2>&1; then
    log error "$tool: git is needed to clone $repo; run: dotyard doctor"
    return 1
  fi
  log info "$tool: cloning $repo into $shown_clone"
  # --depth 1: only the newest commit, which is much faster.
  if ! run_cmd safe_git clone --depth 1 "$repo" "$clone_path"; then
    log error "$tool: cloning $repo failed"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: cloned $shown_clone"
  fi
}

# Removes one clone, when it really is a clone of that repo.
#   $1: the tool
#   $2: the URL of the repo
#   $3: the destination, a path in the home folder
# Exit code: 1 when something else is there. It is left alone.
remove_clone() {
  local tool="$1" repo="$2" clone_path="$HOME/$3" shown_clone actual_repo
  if [[ ! -d $clone_path/.git ]]; then
    return 0
  fi
  shown_clone="$(shorten_home_path "$clone_path")"
  actual_repo="$(safe_git -C "$clone_path" remote get-url origin 2>/dev/null || true)"
  # A URL means the same with and without .git at the end.
  if [[ ${actual_repo%.git} != "${repo%.git}" ]]; then
    log warn "$tool: $shown_clone is a clone of ${actual_repo:-something else}, not $repo; left it alone"
    return 1
  fi
  if is_inside_dotfiles_repo "$clone_path" && ! git_ignores_path "$(resolve_symlinks "$clone_path")"; then
    log warn "$tool: $shown_clone is inside the repo and not gitignored; left it alone"
    return 1
  fi
  if is_home_or_config_folder "$clone_path"; then
    log error "$tool: $shown_clone is your home folder or ~/.config itself; never deleted"
    return 1
  fi
  check_folder_is_without_dotfiles_repo "$tool" "$clone_path" || return 1
  if folder_has_own_repo "$clone_path"; then
    log warn "$tool: a repo from [[repos]] is in $shown_clone, so it stays"
    return 1
  fi
  run_cmd rm -rf "$clone_path"
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: removed the clone $shown_clone"
  fi
}

# Removes all clones of a tool. Do this before its links are removed: an old
# link to a whole folder can be the way to a clone.
#   $1: the tool
# Exit code: 1 when something was left alone.
remove_tool_clones() {
  local tool="$1" clone_line position repo destination all_removed=true
  local -a clone_lines=()
  while IFS= read -r clone_line; do
    clone_lines+=("$clone_line")
  done < <(list_tool_clones "$tool")
  # The last one first: a plugin can be a clone inside the one before it.
  for ((position = ${#clone_lines[@]} - 1; position >= 0; position--)); do
    IFS=$'\t' read -r repo destination <<<"${clone_lines[position]}"
    remove_clone "$tool" "$repo" "$destination" || all_removed=false
  done
  [[ $all_removed == true ]]
}
