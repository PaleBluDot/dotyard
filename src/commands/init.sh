# The init command: gets a dotfiles repo on this machine, remembers its place, and
# goes straight on to the setup screen.
#
# It clones a repo, makes a new one, or uses a folder that already is one. It
# never changes a folder with something in it, never pushes, and makes nothing on
# GitHub.

# The folder for the repo, as a full path. Set by set_init_folder.
INIT_FOLDER=""

# The address that the user typed as an answer, or nothing for a new repo. Set by
# ask_for_dotfiles_repo.
TYPED_REPO_ADDRESS=""

# The message of the first commit in a new repo.
readonly FIRST_COMMIT_MESSAGE="chore: start my dotfiles"

# Sets INIT_FOLDER: the folder after --path, or the place where dotyard looks when
# nothing else is set. Stops the run with exit code 2 when a repo can't be there.
set_init_folder() {
  if [[ -n $PATH_FLAG ]]; then
    set_full_folder_path "$PATH_FLAG"
    INIT_FOLDER="$FULL_PATH"
  else
    INIT_FOLDER="${REPO_FROM_ENVIRONMENT:-$DEFAULT_REPO_FOLDER}"
  fi
  check_init_folder
}

# Stops the run with exit code 2 when INIT_FOLDER can't be the folder of the repo.
# This comes before anything is made: after a clone it would be too late.
check_init_folder() {
  local shown_folder
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"
  # The same check as when it is saved as the repo setting.
  if ! check_conf_value settings repo "$shown_folder"; then
    log error "the repo can't be in $shown_folder: $LINE_MISTAKE"
    exit 2
  fi
  # A .. is still there only when the folder doesn't exist yet.
  if [[ $INIT_FOLDER/ == */../* ]]; then
    log error "the repo can't be in $shown_folder: write the path without .."
    exit 2
  fi
  # The names too, because ~/.config may not be there yet.
  if [[ $INIT_FOLDER == "$HOME" || $INIT_FOLDER == "$HOME/.config" ]] || is_home_or_config_folder "$INIT_FOLDER"; then
    log error "the repo can't be your home folder or ~/.config itself; name a folder for it with --path"
    exit 2
  fi
}

# Sets INIT_FOLDER to the repo that dotyard uses already, when init is run again for that
# same repo. It doesn't have to be in the default folder.
#   $1: the address after init, or nothing
use_known_repo_again() {
  local default_folder="$INIT_FOLDER"
  if [[ -n $PATH_FLAG ]] || ! dotfiles_repo_is_there; then
    return 0
  fi
  INIT_FOLDER="$DOTYARD_REPO"
  if [[ -n $1 ]] && ! repo_is_cloned_already "$1"; then
    INIT_FOLDER="$default_folder"
  fi
}

# Stops the run when dotyard already uses a repo in another folder. Changing that
# has to be a choice, so then the new folder must be named with --path. Also when
# that folder is missing: it can be on a drive that isn't mounted now.
stop_when_another_repo_is_used() {
  local folder_note=""
  if [[ -n $PATH_FLAG || -z $DOTYARD_REPO || $DOTYARD_REPO == "$INIT_FOLDER" ]]; then
    return 0
  fi
  if [[ ! -e $DOTYARD_REPO ]]; then
    folder_note=", which isn't there now (is it on a drive that isn't mounted?)"
  fi
  log error "dotyard already uses the dotfiles repo in $(shorten_home_path "$DOTYARD_REPO")$folder_note. To use another one, name its folder with --path"
  exit 1
}

# Says whether a text is the short name of a repo on GitHub: owner/repo.
#   $1: the text
is_github_repo_name() {
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$ ]]
}

# Stops the run with exit code 2 when a text can't be the address of a git repo,
# or has a password or a command in it. The messages don't show the address.
#   $1: the text
check_repo_address() {
  local address="$1"
  # In variables, because Bash versions disagree on quotes after =~.
  # A password can have any character in it, also a / or a space, so these look at
  # the whole address.
  local password_pattern='://.*:.*@'
  # For the web, a name alone can be a token too. SSH needs its name: git@.
  local web_login_pattern='^[Hh][Tt][Tt][Pp][Ss]?://.*@'
  # The only address without :// that can have an @: name@host:path.
  local ssh_address_pattern='^[^/:@[:space:]]+@[^/:@[:space:]]+:[^@]*$'
  # A folder on this machine has no login, and its name can have an @ in it.
  local local_path_pattern='^(/|[.]/|[.][.]/|~)'
  if [[ $address == *::* ]]; then
    # git runs what comes after ext:: as a command.
    log error "an address with :: in it isn't allowed: git can run a command from it"
    exit 2
  fi
  if [[ ! $address =~ $local_path_pattern ]] &&
    [[ $address =~ $password_pattern || $address =~ $web_login_pattern ||
      ($address != *://* && $address == *@* && ! $address =~ $ssh_address_pattern) ]]; then
    # It would end up in the repo's git config, and in the list of processes.
    log error "leave the name and password out of the address: git asks for them, or uses the login you saved"
    exit 2
  fi
  if [[ $address == *[?]* ]]; then
    log error "leave the ? and what comes after it out of the address: a token can be in there"
    exit 2
  fi
  if [[ $address != */* && $address != *:* ]]; then
    # Without showing it: it can be only a token.
    log error "that isn't a git address or owner/repo"
    exit 2
  fi
}

# Stops the run when the user leaves one of the questions below, also with Ctrl-D.
stop_when_user_leaves_init() {
  if answer_means_leave || [[ $ANSWER_WAS_READ != true && -z $TYPED_ANSWER ]]; then
    print_always "Cancelled; nothing changed. To go on later: dotyard init"
    exit 0
  fi
}

# Prints the folder that init suggests for a repo: ~/Projects/github.com/<owner>/<repo>, or
# ~/Projects/<name> for one that isn't on a server.
#   $1: the address of the repo, or nothing for a new one
print_suggested_repo_folder() {
  local address="$1" server path_on_server
  if [[ -z $address ]]; then
    echo "$HOME/Projects/dotfiles"
  elif is_github_repo_name "$address"; then
    echo "$HOME/Projects/github.com/$(print_owner_and_repo "$address")"
  elif [[ $address == /* || $address == .* || $address == file://* ]]; then
    address="${address%/}"
    echo "$HOME/Projects/$(basename "$address" .git)"
  else
    # https://server/owner/repo, ssh://git@server:22/owner/repo or git@server:owner/repo.
    server="${address#*://}"
    server="${server#*@}"
    path_on_server="${server#*[:/]}"
    server="${server%%[:/]*}"
    if [[ $path_on_server == */* ]]; then
      path_on_server="$(print_owner_and_repo "$address")"
    fi
    echo "$HOME/Projects/$server/${path_on_server%.git}"
  fi
}

# Asks which dotfiles repo to use and where to put it, for dotyard init without an address
# on a computer that has no repo yet. Leaving changes nothing.
# Sets: TYPED_REPO_ADDRESS and INIT_FOLDER.
ask_for_dotfiles_repo() {
  local suggested_folder
  print_on_terminal "Your dotfiles repo has the configs of your tools. dotyard can clone the one you have, or start a new one."
  while true; do
    # The answer isn't logged: it can have a password in it.
    ask_for_answer "Your dotfiles repo (owner/repo or a git address), Enter = start a new one, q = leave: " private
    stop_when_user_leaves_init
    TYPED_REPO_ADDRESS="$TYPED_ANSWER"
    # No shell has filled in a ~ here.
    if [[ $TYPED_ANSWER == "~/"* ]]; then
      expand_home_folder "$TYPED_ANSWER"
      TYPED_REPO_ADDRESS="$FULL_PATH"
    fi
    # In a subshell, because it stops the run at a wrong address. Here it asks again.
    if [[ -z $TYPED_REPO_ADDRESS ]] || (check_repo_address "$TYPED_REPO_ADDRESS"); then
      break
    fi
  done
  # With DOTYARD_REPO set, the user has said it already.
  if [[ -z $REPO_FROM_ENVIRONMENT ]]; then
    suggested_folder="$(print_suggested_repo_folder "$TYPED_REPO_ADDRESS")"
    ask_for_answer "Put it in [$(shorten_home_path "$suggested_folder")], q = leave: "
    stop_when_user_leaves_init
    PATH_FLAG="${TYPED_ANSWER:-$suggested_folder}"
    set_init_folder
  fi
}

# Says whether INIT_FOLDER is a folder with nothing in it. Not for a link: what it
# leads to can belong to something else.
# Exit code: 1 when it isn't, isn't there, or can't be read.
init_folder_is_empty() {
  local folder_content
  [[ -d $INIT_FOLDER && ! -L $INIT_FOLDER ]] || return 1
  folder_content="$(ls -A "$INIT_FOLDER" 2>/dev/null)" || return 1
  [[ -z $folder_content ]]
}

# Stops the run with exit code 1 when someone else can write in INIT_FOLDER, which is
# an empty folder that was there already. They could put their own configs in the
# repo later, and dotyard would run those as the user. The rules are the same as for
# a hook, see link/check-hook-file.sh.
stop_at_folder_of_others() {
  local shown_folder listing problem=""
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"
  # -O: the folder belongs to this user.
  if [[ ! -O $INIT_FOLDER ]]; then
    problem="it belongs to someone else. Name a new folder with --path"
  elif ! listing="$(list_permissions "$INIT_FOLDER")"; then
    problem="can't find out who can write in it. Name a new folder with --path"
  elif [[ $listing == *$'\n'* ]]; then
    # Only macOS prints more lines: the access list.
    problem="it has an access list, which can let others write in it. Remove the list: chmod -N $shown_folder"
  elif [[ ${listing:5:1} == w || ${listing:8:1} == w ]]; then
    # The line starts with, for example, drwxrwxr-x: a w for the group or for
    # everyone else.
    problem="others can write in it. Make it only yours: chmod go-w $shown_folder"
  fi
  if [[ -n $problem ]]; then
    log error "can't use the empty folder $shown_folder, nothing changed: $problem"
    exit 1
  fi
}

# Removes INIT_FOLDER when this run made it and nothing came in it, such as after
# Ctrl-C while cloning. log_run_end calls this at the end of every run.
remove_unused_init_folder() {
  if [[ $INIT_FOLDER_IS_NEW == true ]]; then
    # rmdir only removes an empty folder, so a repo always stays.
    rmdir "$INIT_FOLDER" 2>/dev/null || true
  fi
}

# Makes INIT_FOLDER, empty. An empty folder that is there already is fine too, when
# only the user can write in it. Stops the run with exit code 1 when something else is
# there, or when it can't be made.
# Sets: INIT_FOLDER_IS_NEW, so that the folder is removed when it isn't used.
make_init_folder() {
  local shown_folder
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"
  if init_folder_is_empty; then
    stop_at_folder_of_others
    return 0
  fi
  if [[ ! -e $INIT_FOLDER && ! -L $INIT_FOLDER ]]; then
    # mkdir without -p for the folder itself: it fails when another run of init has
    # made the folder since the line above.
    if run_cmd mkdir -p "$(dirname "$INIT_FOLDER")" && run_cmd mkdir "$INIT_FOLDER"; then
      if [[ $DRY_RUN != true ]]; then
        INIT_FOLDER_IS_NEW=true
      fi
      return 0
    fi
  fi
  if folder_is_dotfiles_repo "$INIT_FOLDER"; then
    log error "$shown_folder is already there; nothing changed. Use it with: dotyard init --path $shown_folder, or name a new folder with --path"
  elif [[ -e $INIT_FOLDER || -L $INIT_FOLDER ]]; then
    log error "$shown_folder is already there; nothing changed. Name a new folder with --path"
  else
    log error "couldn't make the folder $shown_folder (see above)"
  fi
  exit 1
}

# Stops the run with exit code 1 when the repo in INIT_FOLDER isn't complete. Only
# for a folder that was new or empty when this run started. It isn't deleted: dotyard
# never deletes a repo.
stop_at_incomplete_repo() {
  log error "the repo in $(shorten_home_path "$INIT_FOLDER") is incomplete (see above). Remove that folder before you try again"
  exit 1
}

# Stops the run with exit code 1 when an earlier clone into INIT_FOLDER was stopped while
# git wrote the files, such as with Ctrl-C. git writes the index last, after all files. A
# new repo without a commit has no index either, but its HEAD leads to nothing. In a git
# worktree, .git is a file, and the index is somewhere else.
stop_at_half_cloned_repo() {
  if [[ -d $INIT_FOLDER/.git && ! -e $INIT_FOLDER/.git/index ]] &&
    safe_git -C "$INIT_FOLDER" rev-parse --quiet --verify HEAD >/dev/null 2>&1; then
    log error "the repo in $(shorten_home_path "$INIT_FOLDER") is incomplete: cloning it was stopped halfway. Check that nothing of yours is in that folder, remove it, and run dotyard init again"
    exit 1
  fi
}

# Stops the run with exit code 1 when config in INIT_FOLDER is a link.
stop_at_linked_config_folder() {
  if [[ -L $INIT_FOLDER/config ]]; then
    log error "can't use the repo in $(shorten_home_path "$INIT_FOLDER"): $(print_repo_folder_problem "$INIT_FOLDER")"
    exit 1
  fi
}

# Prints the last two parts of a git address: owner/repo, for owner/repo itself, for
# git@github.com:owner/repo.git and for https://github.com/owner/repo.
#   $1: the address
print_owner_and_repo() {
  local address="${1%/}" address_of_owner
  address="${address%.git}"
  # In an SSH address a : comes before the owner.
  address="${address//://}"
  address_of_owner="${address%/*}"
  echo "${address_of_owner##*/}/${address##*/}"
}

# Says whether the repo in INIT_FOLDER was cloned from an address before.
#   $1: the git address, or owner/repo for one on GitHub
repo_is_cloned_already() {
  local cloned_from
  folder_is_dotfiles_repo "$INIT_FOLDER" || return 1
  cloned_from="$(safe_git -C "$INIT_FOLDER" config --get remote.origin.url 2>/dev/null)" || return 1
  [[ $(print_owner_and_repo "$cloned_from") == "$(print_owner_and_repo "$1")" ]]
}

# Clones the user's dotfiles repo into INIT_FOLDER.
#   $1: the git address, or owner/repo for one on GitHub
# Stops the run with exit code 1 when that failed.
clone_dotfiles_repo() {
  local address="$1"
  make_init_folder
  log info "cloning $address into $(shorten_home_path "$INIT_FOLDER")"
  # gh uses the login that the user has there, so a private repo works too.
  if is_github_repo_name "$address" && gh auth token >/dev/null 2>&1; then
    if run_cmd safe_gh repo clone "$address" "$INIT_FOLDER"; then
      return 0
    fi
  else
    if is_github_repo_name "$address"; then
      address="https://github.com/$address.git"
    fi
    if run_cmd safe_git clone -- "$address" "$INIT_FOLDER"; then
      return 0
    fi
  fi
  # git leaves the folder empty when it couldn't download anything. A new one is then
  # removed at the end of the run.
  if ! init_folder_is_empty; then
    stop_at_incomplete_repo
  fi
  log error "couldn't clone $address (see above). Is this computer online? If the repo is private, log in with: gh auth login, or use its SSH address, such as git@github.com:owner/repo.git"
  exit 1
}

# Makes a new dotfiles repo in INIT_FOLDER, with an empty config/ folder and one
# commit. Stops the run with exit code 1 when that failed.
create_empty_dotfiles_repo() {
  make_init_folder
  # git doesn't keep an empty folder, so config/ gets an empty file.
  if ! run_cmd mkdir "$INIT_FOLDER/config" ||
    ! run_cmd touch "$INIT_FOLDER/config/.gitkeep" ||
    ! run_cmd safe_git init --quiet "$INIT_FOLDER" ||
    ! run_cmd safe_git -C "$INIT_FOLDER" add config/.gitkeep; then
    stop_at_incomplete_repo
  fi
  # On a new computer git doesn't know the user yet. The setup screen asks for that, and
  # then makes the commit: make_waiting_first_commit in ui/setup-git-identity.sh.
  if [[ $DRY_RUN != true ]] && has_terminal &&
    { ! git_knows_setting user.name || ! git_knows_setting user.email; }; then
    return 0
  fi
  commit_new_dotfiles_repo "$INIT_FOLDER"
}

# Makes the first commit in a new repo. The repo works without it, so a failure is no
# reason to stop.
#   $1: the folder of the repo
commit_new_dotfiles_repo() {
  if ! run_cmd safe_git -C "$1" commit --quiet -m "$FIRST_COMMIT_MESSAGE"; then
    log warn "git couldn't make the first commit (see above). Later, run: git -C \"$1\" commit -m \"$FIRST_COMMIT_MESSAGE\""
  fi
}

# Makes this run use the repo in INIT_FOLDER, and saves its place in
# dotyard.conf. Stops the run with exit code 1 when it can't be saved.
remember_dotfiles_repo() {
  DOTYARD_REPO="$INIT_FOLDER"
  set_dotfiles_repo_paths
  if ! import_old_settings || ! save_setting repo "$(shorten_home_path "$INIT_FOLDER")"; then
    # A dry run hasn't made or cloned it.
    if [[ $DRY_RUN != true ]]; then
      log error "the repo is in $(shorten_home_path "$INIT_FOLDER"), but dotyard couldn't remember that"
    fi
    exit 1
  fi
  if [[ -n $REPO_FROM_ENVIRONMENT && $REPO_FROM_ENVIRONMENT != "$INIT_FOLDER" ]]; then
    log warn "DOTYARD_REPO is set to $REPO_FROM_ENVIRONMENT, and that comes first. Take it out of your shell's startup file to use the new folder"
  fi
}

# Starts the setup screen in this same run. Without a terminal it only says what
# to run.
start_setup_after_init() {
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would start dotyard setup after this, on a terminal"
    return 0
  fi
  if ! has_terminal; then
    log success "ready; run: dotyard setup"
    return 0
  fi
  SETUP_STARTED_BY_INIT=true
  # init has no --force, so a --force given to it must not make setup skip the
  # backups. --path was for init, and setup would warn about it.
  FORCE=false
  PATH_FLAG=""
  COMMAND_NAME=setup
  # init can have read the tools already, and setup can offer more of them. See
  # load_tools_to_offer.
  if [[ $MANIFEST_LOADED == true ]]; then
    reload_manifest
  fi
  prepare_command setup
  cmd_setup
}

# Prints what to do about a repo without a config/ folder, for messages.
print_config_folder_advice() {
  echo "$(shorten_home_path "$INIT_FOLDER") has no config/ folder. Make one in it, with one folder for each tool: config/<tool>"
}

# Runs dotyard init.
#   $1: the git address or owner/repo. Without it, --path or a new repo is used.
# Exit code: 1 when it failed, 2 for wrong arguments.
cmd_init() {
  local address="${1:-}" shown_folder
  if [[ $# -gt 1 ]]; then
    # Without showing them: one can have a password in it.
    log error "init takes one address (got $# words)"
    exit 2
  fi
  if ! git_works; then
    if [[ $DOTYARD_OS == macos ]]; then
      log error "git isn't installed; run: xcode-select --install"
    else
      log error "git isn't installed; run: dotyard doctor fix"
    fi
    exit 1
  fi
  set_init_folder
  use_known_repo_again "$address"
  stop_when_another_repo_is_used
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"
  stop_at_half_cloned_repo
  if [[ -z $address && -z $PATH_FLAG && $DRY_RUN != true ]] && has_terminal &&
    { init_folder_is_empty || [[ ! -e $INIT_FOLDER && ! -L $INIT_FOLDER ]]; }; then
    ask_for_dotfiles_repo
    address="$TYPED_REPO_ADDRESS"
    shown_folder="$(shorten_home_path "$INIT_FOLDER")"
    # The folder can be another one now.
    stop_at_half_cloned_repo
  fi

  if [[ -n $address ]]; then
    check_repo_address "$address"
    if repo_is_cloned_already "$address"; then
      log info "using the dotfiles repo in $shown_folder: it is cloned already"
    else
      clone_dotfiles_repo "$address"
      stop_at_linked_config_folder
    fi
  elif folder_is_dotfiles_repo "$INIT_FOLDER"; then
    log info "using the dotfiles repo in $shown_folder"
  elif [[ -e $INIT_FOLDER/.git ]]; then
    stop_at_linked_config_folder
    log error "$(print_config_folder_advice); nothing changed"
    exit 1
  elif [[ -e $INIT_FOLDER || -L $INIT_FOLDER ]] && ! init_folder_is_empty; then
    log error "$shown_folder is there, but it isn't a git repo with a config/ folder; nothing changed"
    exit 1
  else
    create_empty_dotfiles_repo
    remember_dotfiles_repo
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, would make a new dotfiles repo in $shown_folder"
      return 0
    fi
    log success "new dotfiles repo: $shown_folder. Put a config from ~/.config in it with: dotyard add <tool>"
    start_setup_after_init
    return 0
  fi

  remember_dotfiles_repo
  # A repo with another layout can be cloned, but has nothing to set up yet.
  if [[ $DRY_RUN != true && ! -d $INIT_FOLDER/config ]]; then
    log warn "$(print_config_folder_advice)"
    return 0
  fi
  start_setup_after_init
}
