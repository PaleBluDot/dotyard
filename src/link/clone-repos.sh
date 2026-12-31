# Clones the git repos a tool has in its [[clone]] section, and removes them on unlink.
# A clone with something of the user in it is never removed.

# The clones that remove_tool_clones has removed, one full path per line. After a dry run
# they are still there, and then they don't count as something of the user.
REMOVED_CLONES=""

# The clones that remove_tool_clones left alone, one per line, with the reason.
CLONES_THAT_STAY=""

# Why a clone has to stay, empty when it can go. Set by set_reason_to_keep_clone.
REASON_TO_KEEP_CLONE=""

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
    log error "$tool: git is needed to clone $repo; run: dotyard doctor fix"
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

# Looks for anything in a tool's clone that can be the user's own work: another git repo, a
# file that isn't from the server, a change, or a commit that no server has. When git or
# find fails, nobody knows, so that is a reason to keep the clone too.
#   $1: the full path of the clone
# Sets: REASON_TO_KEEP_CLONE.
set_reason_to_keep_clone() {
  local clone_path="$1" git_folders git_folder changes change changed_path own_commit
  REASON_TO_KEEP_CLONE=""
  # Everything that is called .git, except the one of the clone itself.
  if ! git_folders="$(cd "$clone_path" && find . -mindepth 2 -name .git)"; then
    REASON_TO_KEEP_CLONE="not every folder in it can be read"
    return 0
  fi
  while IFS= read -r git_folder; do
    git_folder="${git_folder#./}"
    if [[ -n $git_folder ]] && ! clone_was_removed "$clone_path/${git_folder%/.git}"; then
      REASON_TO_KEEP_CLONE="there is another git repo in it: ${git_folder%/.git}"
      return 0
    fi
  done <<<"$git_folders"

  # git status can run filters from the user's git config, so it doesn't get that config
  # here. Without a filter, a file can only look changed when it isn't, and then the clone
  # stays. --ignored: the user's own files are often ignored, as in oh-my-zsh/custom.
  if ! changes="$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 safe_git --no-optional-locks \
    -C "$clone_path" status --porcelain --untracked-files=all --ignored 2>/dev/null)"; then
    REASON_TO_KEEP_CLONE="git can't say what was changed in it"
    return 0
  fi
  # Each line is two letters for the kind of change, a space and the path.
  while IFS= read -r change; do
    changed_path="${change:3}"
    case "$change" in
      # What zsh and its plugins make themselves, and git ignores: a cache, and compiled scripts.
      "" | "!! cache/"* | "!! "*.zwc) continue ;;
    esac
    if ! clone_was_removed "$clone_path/${changed_path%/}"; then
      REASON_TO_KEEP_CLONE="this was added or changed in it: $changed_path"
      return 0
    fi
  done <<<"$changes"

  # In every branch, tag and stash, and in HEAD when that is on no branch.
  if ! own_commit="$(safe_git -C "$clone_path" rev-list --max-count=1 --all HEAD --not --remotes 2>/dev/null)"; then
    REASON_TO_KEEP_CLONE="git can't say whether all its commits are on the server"
  elif [[ -n $own_commit ]]; then
    REASON_TO_KEEP_CLONE="it has a commit that isn't on the server: ${own_commit:0:10}"
  fi
}

# Says whether remove_tool_clones has removed a clone.
#   $1: its full path
clone_was_removed() {
  [[ $'\n'$REMOVED_CLONES == *$'\n'"$1"$'\n'* ]]
}

# Removes one clone, when it really is a clone of that repo and has nothing of the user
# in it.
#   $1: the tool
#   $2: the URL of the repo
#   $3: the destination, a path in the home folder
# Adds the clone to REMOVED_CLONES, or to CLONES_THAT_STAY when it was left alone.
# Exit code: 1 when something is wrong with it or it couldn't be removed, after saying so.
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
    CLONES_THAT_STAY+="$shown_clone, because it is a clone of something else"$'\n'
    return 0
  fi
  if is_inside_dotfiles_repo "$clone_path" && ! git_ignores_path "$(resolve_symlinks "$clone_path")"; then
    log warn "$tool: $shown_clone is inside the repo and not gitignored; left it alone"
    CLONES_THAT_STAY+="$shown_clone, because it is inside your dotfiles repo and not gitignored"$'\n'
    return 0
  fi
  if is_home_or_config_folder "$clone_path"; then
    log error "$tool: $shown_clone is your home folder or ~/.config itself; never deleted"
    return 1
  fi
  check_folder_is_without_dotfiles_repo "$tool" "$clone_path" || return 1
  if folder_has_own_repo "$clone_path"; then
    log warn "$tool: a repo from [[repos]] is in $shown_clone, so it stays"
    CLONES_THAT_STAY+="$shown_clone, because a repo from [[repos]] is in it"$'\n'
    return 0
  fi
  set_reason_to_keep_clone "$clone_path"
  if [[ -n $REASON_TO_KEEP_CLONE ]]; then
    log warn "$tool: $shown_clone stays, because $REASON_TO_KEEP_CLONE; delete that folder yourself when you don't need it"
    CLONES_THAT_STAY+="$shown_clone, because $REASON_TO_KEEP_CLONE"$'\n'
    return 0
  fi
  if ! run_cmd rm -rf "$clone_path"; then
    log error "$tool: couldn't remove all of $shown_clone"
    return 1
  fi
  REMOVED_CLONES+="$clone_path"$'\n'
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: removed the clone $shown_clone"
  fi
}

# Removes all clones of a tool. Do this before its links are removed: an old
# link to a whole folder can be the way to a clone.
#   $1: the tool
# Sets: CLONES_THAT_STAY. A clone that stays, such as one with something of the user in it,
# isn't a failure.
# Exit code: 1 when a clone couldn't be removed.
remove_tool_clones() {
  local tool="$1" clone_line position repo destination all_removed=true
  local -a clone_lines=()
  REMOVED_CLONES=""
  CLONES_THAT_STAY=""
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
