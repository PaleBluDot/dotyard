# Finds the user's dotfiles repo and the folder dotyard itself is in.
#
# find_dotfiles_repo sets DOTYARD_REPO (the dotfiles repo), DOTYARD_FOLDER
# (dotyard's own folder), RUNNING_FROM_FILE (false when piped into bash), and
# the paths of the manifest, the hooks and the settings file.
#
# dotyard only uses a repo that the user named or put in the default folder. It
# never clones one by itself.

# The folder dotyard is in, for the link of its own command. Empty when dotyard
# is piped into bash.
DOTYARD_FOLDER=""

# Prints the folder a file is really in, after following links to it.
#   $1: the file
# Exit code: not 0 when that folder doesn't exist.
folder_of_real_file() {
  local file_path="$1" link_target
  while [[ -L $file_path ]]; do
    link_target="$(readlink "$file_path")"
    case "$link_target" in
      /*) file_path="$link_target" ;;
      # A relative link starts from the folder the link is in.
      *) file_path="$(dirname "$file_path")/$link_target" ;;
    esac
  done
  (cd "$(dirname "$file_path")" 2>/dev/null && pwd -P)
}

# Says whether a folder is a dotfiles repo that dotyard can use: a git repo with
# a config/ folder.
#   $1: the folder
folder_is_dotfiles_repo() {
  # In a git worktree, .git is a file.
  [[ -d $1/config && -e $1/.git ]]
}

# Sets DOTYARD_REPO to the first of these: DOTYARD_REPO in the environment, the
# repo setting, and the default folder when there is a dotfiles repo in it. Sets
# it to nothing when there is none.
choose_dotfiles_repo() {
  local repo_setting
  if [[ -n $REPO_FROM_ENVIRONMENT ]]; then
    DOTYARD_REPO="$REPO_FROM_ENVIRONMENT"
    log debug "DOTYARD_REPO from the environment: $DOTYARD_REPO"
    return 0
  fi
  DOTYARD_REPO=""
  # Read here first: inside $(...) it would have to be read again later.
  load_machine_config
  repo_setting="$(print_setting repo)"
  if [[ -n $repo_setting ]]; then
    expand_home_folder "$repo_setting"
    DOTYARD_REPO="$FULL_PATH"
    log debug "DOTYARD_REPO from the repo setting: $DOTYARD_REPO"
  elif folder_is_dotfiles_repo "$DEFAULT_REPO_FOLDER"; then
    DOTYARD_REPO="$DEFAULT_REPO_FOLDER"
    log debug "DOTYARD_REPO not set; using the default folder: $DOTYARD_REPO"
  else
    log debug "DOTYARD_REPO not set and no dotfiles repo found"
  fi
}

# Sets the paths that are inside the dotfiles repo. Call this again when
# DOTYARD_REPO changes.
set_dotfiles_repo_paths() {
  # The list of all tools, manifest.yml, and the hooks.
  DOTYARD_TOOLS=""
  HOOKS_DIR=""
  if [[ -n $DOTYARD_REPO ]]; then
    DOTYARD_TOOLS="$DOTYARD_REPO/config/dotfiles/manifest.yml"
    HOOKS_DIR="$DOTYARD_REPO/config/dotfiles/hooks"
  fi
  # Exported for the hooks.
  export DOTYARD_REPO
  log debug "DOTYARD_TOOLS: ${DOTYARD_TOOLS:-<none>}"
}

# Finds dotyard's folder and the dotfiles repo, and sets every path that depends
# on them.
find_dotfiles_repo() {
  # SELF_FILE is the file the user started. The launcher and the combined file
  # set it on their first lines. It is empty when dotyard is piped into bash.
  if [[ -n $SELF_FILE && -f $SELF_FILE ]]; then
    RUNNING_FROM_FILE=true
    DOTYARD_FOLDER="$(folder_of_real_file "$SELF_FILE")"
  fi

  # Outside the repo, never committed: what this machine uses, dotyard.conf. It
  # comes first, because it can say where the repo is.
  CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotyard"
  DOTYARD_CONFIG="$CONFIG_DIR/dotyard.conf"
  export DOTYARD_CONFIG

  choose_dotfiles_repo
  set_dotfiles_repo_paths
}

# Says whether there is a folder where the dotfiles repo should be.
dotfiles_repo_is_there() {
  [[ -n $DOTYARD_REPO && -d $DOTYARD_REPO ]]
}

# Prints why there is no dotfiles repo and what to do, for messages.
print_missing_repo_message() {
  if [[ -z $DOTYARD_REPO ]]; then
    echo "no dotfiles repo on this machine yet; run: dotyard init <git address or owner/repo>, or dotyard init for a new one"
  elif [[ -n $REPO_FROM_ENVIRONMENT ]]; then
    echo "DOTYARD_REPO is set to $DOTYARD_REPO, but that folder doesn't exist; correct it, or run: dotyard init"
  else
    echo "the repo setting is $DOTYARD_REPO, but that folder doesn't exist; correct it with: dotyard config set repo <folder>, or run: dotyard init --path <folder>"
  fi
}

# Stops the run with exit code 1 when there is no dotfiles repo, and says what to
# do. For commands that need one.
require_dotfiles_repo() {
  if ! dotfiles_repo_is_there; then
    log error "$(print_missing_repo_message)"
    exit 1
  fi
}
