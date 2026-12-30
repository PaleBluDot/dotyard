# Clones the user's own repos, from [[repos]] in dotyard.conf.
#
# They hold the user's own work. So a folder that is there is never changed, moved,
# pulled or deleted, and unlink and wipe leave these repos alone. That makes them
# different from the [[clone]] of a tool, in clone-repos.sh.

# The repos that couldn't be cloned, with commas between. Set by clone_own_repos.
FAILED_OWN_REPOS=""

# The file with what the last clone printed. Set by clone_own_repo.
CLONE_OUTPUT_FILE=/dev/null

# What is at the place of a repo. Set by set_own_repo_state:
#   absent      nothing, or an empty folder
#   cloned      this repo
#   incomplete  this repo, but cloning it was stopped halfway, or it is still empty
#   in-the-way  something else
OWN_REPO_STATE=""

# Finds out what is at the place of a repo. Changes nothing.
#   $1: owner/repo or the git address
#   $2: the full path of the folder
# Sets: OWN_REPO_STATE.
set_own_repo_state() {
  local wanted_repo folder="$2" remote_address remote_addresses
  OWN_REPO_STATE=in-the-way
  if [[ ! -e $folder && ! -L $folder ]]; then
    OWN_REPO_STATE=absent
  elif [[ -e $folder/.git ]]; then
    # Every remote counts, because origin can be the user's fork. Each line is the name
    # of the setting, a space and the address.
    remote_addresses="$(safe_git -C "$folder" config --get-regexp '^remote\..*\.url$' 2>/dev/null)" || return 0
    # The same repo can have an https and an SSH address, so only the end is compared.
    wanted_repo="$(print_owner_and_repo "$1")"
    while read -r _ remote_address; do
      if [[ $(print_owner_and_repo "$remote_address") == "$wanted_repo" ]]; then
        OWN_REPO_STATE=cloned
      fi
    done <<<"$remote_addresses"
    # git writes the address first, then the commits, and the index last, after all files.
    if [[ $OWN_REPO_STATE == cloned ]] &&
      { ! safe_git -C "$folder" rev-parse --quiet --verify HEAD >/dev/null 2>&1 ||
        [[ -d $folder/.git && ! -e $folder/.git/index ]]; }; then
      OWN_REPO_STATE=incomplete
    fi
  elif [[ -d $folder && ! -L $folder && -r $folder && -z $(ls -A "$folder") ]]; then
    OWN_REPO_STATE=absent
  fi
}

# Says that a repo isn't complete, and what to do. dotyard never deletes it: there can be
# work of the user in it.
#   $1: owner/repo or the git address
#   $2: the folder, as shown to the user
warn_about_incomplete_repo() {
  log warn "repo $1: $2 isn't complete: cloning it was stopped halfway, or the repo is still empty. If it was stopped, check that nothing of yours is in that folder, delete it and run: dotyard link"
}

# Clones every repo in [[repos]] that isn't there yet. link, setup and update call this
# once, after the tools. When one fails, the others are still cloned. Only after one that
# can't be reached it stops: without a network, each one can take minutes to fail.
# Sets: FAILED_OWN_REPOS.
clone_own_repos() {
  local address destination exit_code
  FAILED_OWN_REPOS=""
  load_machine_config
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    if [[ -z $address ]]; then
      continue
    fi
    WORK_IN_PROGRESS="repo $address"
    expand_home_folder "$destination"
    exit_code=0
    clone_own_repo "$address" "$FULL_PATH" || exit_code=$?
    if [[ $exit_code -ne 0 ]]; then
      FAILED_OWN_REPOS="${FAILED_OWN_REPOS:+$FAILED_OWN_REPOS, }repo $address"
    fi
    if [[ $exit_code -eq 2 ]]; then
      break
    fi
  done <<<"$OWN_REPOS"
  WORK_IN_PROGRESS=""
}

# Clones one repo when it isn't there yet. Something else in its place is named and left
# alone. That isn't a failure: the user can have put it there on purpose.
#   $1: owner/repo or the git address
#   $2: the full path of the folder
# Exit code: 1 when cloning failed, and 2 when that was because of the network, after
# saying so.
clone_own_repo() {
  local address="$1" folder="$2" shown_folder exit_code=0
  shown_folder="$(shorten_home_path "$folder")"
  set_own_repo_state "$address" "$folder"
  case "$OWN_REPO_STATE" in
    cloned)
      log debug "repo $address: already in $shown_folder"
      return 0
      ;;
    incomplete)
      warn_about_incomplete_repo "$address" "$shown_folder"
      return 0
      ;;
    in-the-way)
      log warn "repo $address: not cloned, because $shown_folder is something else; left it alone"
      return 0
      ;;
  esac
  if ! command -v git >/dev/null 2>&1; then
    log error "repo $address: git is needed to clone it; run: dotyard doctor"
    return 1
  fi
  # git in the dotfiles repo would see it as a change there.
  if is_inside_dotfiles_repo "$folder" && ! git_ignores_path "$folder"; then
    log error "repo $address: $shown_folder is in your dotfiles repo; choose another folder in [[repos]]"
    return 1
  fi
  log info "repo $address: cloning it into $shown_folder"
  CLONE_OUTPUT_FILE=/dev/null
  if [[ $DRY_RUN != true ]]; then
    # Without this file, the clone still works. Only the reason of a failure isn't known.
    CLONE_OUTPUT_FILE="$(mktemp)" || CLONE_OUTPUT_FILE=/dev/null
  fi
  if ! run_clone_with_login "$address" "$folder"; then
    exit_code=1
    if clone_failed_because_of_network; then
      exit_code=2
    fi
  fi
  if [[ $CLONE_OUTPUT_FILE != /dev/null ]]; then
    rm -f "$CLONE_OUTPUT_FILE"
  fi
  if [[ $exit_code -eq 2 ]]; then
    log error "repo $address: the server can't be reached. Check your network and the address. The repos after it in [[repos]] weren't tried"
  elif [[ $exit_code -eq 1 ]]; then
    log error "repo $address: cloning it failed. Is it private? Log in with: gh auth login, or use its SSH address, such as git@github.com:owner/repo.git"
  fi
  if [[ $exit_code -ne 0 ]]; then
    return "$exit_code"
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "repo $address: cloned into $shown_folder"
    FINISHED_WORK="${FINISHED_WORK:+$FINISHED_WORK, }repo $address"
  fi
}

# Runs git or gh through safe_git or safe_gh, and also saves what it prints in
# CLONE_OUTPUT_FILE. run_cmd leaves out safe_ when it shows a command, so the user sees
# "command git clone ...", which works when they copy it.
#   $1: git or gh
#   $2 and on: its arguments
# Exit code: the one of git or gh.
safe_command() {
  local program="$1"
  shift
  # -i: after Ctrl-C, git still has to clean up, and it needs someone who reads its output.
  "safe_$program" "$@" 2>&1 | tee -i "$CLONE_OUTPUT_FILE"
}

# Says whether the last clone failed because its server can't be reached. A server that
# answers and refuses doesn't count, because then the next repo can still work.
clone_failed_because_of_network() {
  # The messages of curl, ssh and gh. curl says "Failed to connect ... after 130000 ms"
  # when there was no answer. With only a few ms, the server refused.
  grep -qiE 'could not resolve host|timed out|after [0-9]{5,} ms|network is unreachable|no route to host|error connecting to|dial tcp' "$CLONE_OUTPUT_FILE"
}

# Runs git clone with the login that the user has: the one of gh for owner/repo, and
# otherwise the one that git or SSH has saved. git doesn't ask for a name and password,
# so that a run with many repos doesn't stop at each private one. SSH can still ask for
# the passphrase of a key, or about a server it doesn't know. With all commits, because
# the user works in these repos.
#   $1: owner/repo or the git address
#   $2: the full path of the folder
# Exit code: not 0 when it failed.
run_clone_with_login() {
  local address="$1" folder="$2"
  if is_github_repo_name "$address"; then
    if gh_is_logged_in; then
      GIT_TERMINAL_PROMPT=0 run_cmd safe_command gh repo clone "$address" "$folder"
      return
    fi
    address="https://github.com/$address.git"
  fi
  GIT_TERMINAL_PROMPT=0 run_cmd safe_command git clone -- "$address" "$folder"
}

# Prints the full path of the folder of each repo in [[repos]], one per line, also when
# it isn't cloned yet.
list_own_repo_folders() {
  local address destination
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    if [[ -n $address ]]; then
      expand_home_folder "$destination"
      echo "$FULL_PATH"
    fi
  done <<<"$OWN_REPOS"
}

# Says whether a folder is the place of one of the user's own repos, or has one in it.
# Such a folder is never deleted.
#   $1: the full path of the folder
folder_has_own_repo() {
  local own_folder real_folder
  real_folder="$(resolve_symlinks "$1")"
  while IFS= read -r own_folder; do
    # The slashes keep a folder such as site-old from matching site.
    if [[ -n $own_folder && $(resolve_symlinks "$own_folder")/ == "$real_folder/"* ]]; then
      return 0
    fi
  done <<<"$(list_own_repo_folders)"
  return 1
}

# Checks the repos in [[repos]], for dotyard doctor. One that isn't there is only a
# warning, because dotyard link clones it. Says nothing when dotyard.conf has none.
check_own_repos() {
  local address destination shown_folder all_are_cloned=true
  load_machine_config
  if [[ -z $OWN_REPOS ]]; then
    return 0
  fi
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    if [[ -z $address ]]; then
      continue
    fi
    expand_home_folder "$destination"
    shown_folder="$(shorten_home_path "$FULL_PATH")"
    set_own_repo_state "$address" "$FULL_PATH"
    case "$OWN_REPO_STATE" in
      absent) log warn "repo $address: not in $shown_folder yet (dotyard link clones it)" ;;
      incomplete) warn_about_incomplete_repo "$address" "$shown_folder" ;;
      in-the-way) log warn "repo $address: $shown_folder is something else; move it, or choose another folder in [[repos]]" ;;
    esac
    if [[ $OWN_REPO_STATE != cloned ]]; then
      all_are_cloned=false
    fi
  done <<<"$OWN_REPOS"
  if [[ $all_are_cloned == true ]]; then
    report_passed_check "repos: all cloned"
  fi
}
