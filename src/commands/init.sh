# The init command: gets a dotfiles repo on this machine and remembers its place.
#
# It clones a repo, makes a new one, or uses a folder that already is one. It
# never changes a folder that is there, never pushes, and makes nothing on
# GitHub.

# The folder for the repo, as a full path. Set by set_init_folder.
INIT_FOLDER=""

# Sets INIT_FOLDER: the folder after --path, or the place where dotyard looks when
# nothing else is set.
set_init_folder() {
  if [[ -n $PATH_FLAG ]]; then
    set_full_folder_path "$PATH_FLAG"
    INIT_FOLDER="$FULL_PATH"
  else
    INIT_FOLDER="${REPO_FROM_ENVIRONMENT:-$DEFAULT_REPO_FOLDER}"
  fi
}

# Stops the run when dotyard already uses a repo in another folder. Changing that
# has to be a choice, so then the new folder must be named with --path.
stop_when_another_repo_is_used() {
  if [[ -z $PATH_FLAG && $DOTYARD_REPO != "$INIT_FOLDER" ]] && dotfiles_repo_is_there; then
    log error "dotyard already uses the dotfiles repo in $(shorten_home_path "$DOTYARD_REPO"). To use another one, name its folder with --path"
    exit 1
  fi
}

# Says whether a text is the short name of a repo on GitHub: owner/repo.
#   $1: the text
is_github_repo_name() {
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$ ]]
}

# Stops the run with exit code 2 when a text can't be the address of a git repo.
#   $1: the text
check_repo_address() {
  local address="$1"
  if [[ $address =~ ^https?://[^/]*@ ]]; then
    # It would end up in the repo's git config, and in the list of processes.
    log error "leave the name and password out of the address: git asks for them, or uses the login you saved"
    exit 2
  fi
  if [[ $address != */* && $address != *:* ]]; then
    log error "$address isn't a git address or owner/repo"
    exit 2
  fi
}

# Clones the user's dotfiles repo into INIT_FOLDER.
#   $1: the git address, or owner/repo for one on GitHub
# Stops the run with exit code 1 when that failed.
clone_dotfiles_repo() {
  local address="$1" shown_folder
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"
  if [[ -e $INIT_FOLDER || -L $INIT_FOLDER ]]; then
    log error "$shown_folder is already there; nothing changed. Use it with: dotyard init --path $shown_folder, or name a new folder with --path"
    exit 1
  fi
  log info "cloning $address into $shown_folder"
  # gh uses the login that the user has there, so a private repo works too.
  if is_github_repo_name "$address" && gh auth token >/dev/null 2>&1; then
    if run_cmd gh repo clone "$address" "$INIT_FOLDER"; then
      return 0
    fi
  else
    if is_github_repo_name "$address"; then
      address="https://github.com/$address.git"
    fi
    if run_cmd git clone -- "$address" "$INIT_FOLDER"; then
      return 0
    fi
  fi
  log error "couldn't clone $address. Is it private? Log in with: gh auth login, or use its SSH address, such as git@github.com:owner/repo.git"
  exit 1
}

# Makes a new dotfiles repo in INIT_FOLDER, with an empty config/ folder and one
# commit. Stops the run with exit code 1 when that failed.
create_empty_dotfiles_repo() {
  # mkdir without -p for the folder itself: it fails when something is there.
  # git doesn't keep an empty folder, so config/ gets an empty file.
  if ! run_cmd mkdir -p "$(dirname "$INIT_FOLDER")" ||
    ! run_cmd mkdir "$INIT_FOLDER" ||
    ! run_cmd mkdir "$INIT_FOLDER/config" ||
    ! run_cmd touch "$INIT_FOLDER/config/.gitkeep" ||
    ! run_cmd git init --quiet "$INIT_FOLDER" ||
    ! run_cmd git -C "$INIT_FOLDER" add config/.gitkeep; then
    log error "couldn't make a dotfiles repo in $(shorten_home_path "$INIT_FOLDER")"
    exit 1
  fi
  # The repo works without the commit, so this is no reason to stop.
  if ! run_cmd git -C "$INIT_FOLDER" commit --quiet -m "chore: start my dotfiles"; then
    log warn "git couldn't make the first commit (see above). Later, run: git -C \"$INIT_FOLDER\" commit -m \"chore: start my dotfiles\""
  fi
}

# Makes this run use the repo in INIT_FOLDER, and saves its place in
# dotyard.conf. Stops the run with exit code 1 when it can't be saved.
remember_dotfiles_repo() {
  DOTYARD_REPO="$INIT_FOLDER"
  set_dotfiles_repo_paths
  if ! import_old_settings || ! save_setting repo "$(shorten_home_path "$INIT_FOLDER")"; then
    log error "the repo is in $(shorten_home_path "$INIT_FOLDER"), but dotyard couldn't remember that"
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
  # init has no --force, so a --force given to it must not make setup skip the
  # backups.
  FORCE=false
  COMMAND_NAME=setup
  prepare_command setup
  cmd_setup
}

# Runs dotyard init.
#   $1: the git address or owner/repo. Without it, --path or a new repo is used.
# Exit code: 1 when it failed, 2 for wrong arguments.
cmd_init() {
  local address="${1:-}" shown_folder
  if [[ $# -gt 1 ]]; then
    log error "init takes one address (got: $*)"
    exit 2
  fi
  # A mistake in dotyard.conf would only show after cloning.
  stop_at_config_mistakes
  if ! command -v git >/dev/null 2>&1; then
    log error "git isn't installed; run: dotyard doctor"
    exit 1
  fi
  set_init_folder
  stop_when_another_repo_is_used
  shown_folder="$(shorten_home_path "$INIT_FOLDER")"

  if [[ -n $address ]]; then
    check_repo_address "$address"
    clone_dotfiles_repo "$address"
  elif folder_is_dotfiles_repo "$INIT_FOLDER"; then
    log info "using the dotfiles repo in $shown_folder"
  elif [[ -e $INIT_FOLDER || -L $INIT_FOLDER ]]; then
    log error "$shown_folder is there, but it isn't a git repo with a config/ folder; nothing changed"
    exit 1
  else
    create_empty_dotfiles_repo
    remember_dotfiles_repo
    # There is nothing to choose from on the setup screen yet.
    log success "new dotfiles repo: $shown_folder. Put a config from ~/.config in it with: dotyard add <tool>"
    return 0
  fi

  remember_dotfiles_repo
  # A repo with another layout can be cloned, but has nothing to set up yet.
  if [[ $DRY_RUN != true && ! -d $INIT_FOLDER/config ]]; then
    log warn "$shown_folder has no config/ folder, and that is where dotyard looks for your configs: config/<tool>"
    return 0
  fi
  start_setup_after_init
}
