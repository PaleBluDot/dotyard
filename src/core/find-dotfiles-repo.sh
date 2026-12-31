# Finds the user's dotfiles repo and the folder dotyard itself is in.
#
# find_dotfiles_repo sets DOTYARD_REPO (the dotfiles repo), DOTYARD_FOLDER
# (dotyard's own folder), RUNNING_FROM_FILE (false when piped into bash), and
# the paths of its tools, and of the hooks and dotyard.conf.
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
# a config/ folder. That can't be a link: it could lead to the user's real
# ~/.config, and dotyard deletes and replaces files in config/.
#   $1: the folder
folder_is_dotfiles_repo() {
  # In a git worktree, .git is a file.
  [[ -d $1/config && ! -L $1/config && -e $1/.git ]]
}

# Sets DOTYARD_REPO to the first of these: DOTYARD_REPO in the environment, the
# repo setting, and the default folder when there is a dotfiles repo in it. Sets
# it to nothing when there is none.
choose_dotfiles_repo() {
  local repo_setting
  # Read here first: inside $(...) it would have to be read again later. Also when
  # the environment names the repo, because main then looks for mistakes in it.
  load_machine_config
  if [[ -n $REPO_FROM_ENVIRONMENT ]]; then
    # init saves this path and compares it with others, so it has to be a full one.
    set_full_folder_path "$REPO_FROM_ENVIRONMENT"
    REPO_FROM_ENVIRONMENT="$FULL_PATH"
    DOTYARD_REPO="$FULL_PATH"
    log debug "DOTYARD_REPO from the environment: $DOTYARD_REPO"
    return 0
  fi
  DOTYARD_REPO=""
  repo_setting="$(print_setting repo)"
  if [[ -n $repo_setting ]]; then
    set_full_folder_path "$repo_setting"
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
  # The folder with a folder or file for each tool.
  DOTYARD_TOOLS=""
  if [[ -n $DOTYARD_REPO ]]; then
    DOTYARD_TOOLS="$DOTYARD_REPO/config"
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

  # Outside the repo, never committed: what this machine uses, the user's changes
  # to the manifests, and the user's hooks. It comes first, because it can say
  # where the repo is.
  CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotyard"
  DOTYARD_CONFIG="$CONFIG_DIR/dotyard.conf"
  HOOKS_DIR="$CONFIG_DIR/hooks"
  export DOTYARD_CONFIG

  choose_dotfiles_repo
  set_dotfiles_repo_paths
}

# Says whether dotyard knows a dotfiles repo, and it is there and can be used.
dotfiles_repo_is_there() {
  [[ -n $DOTYARD_REPO ]] && folder_is_dotfiles_repo "$DOTYARD_REPO"
}

# Prints the ways to give dotyard a dotfiles repo, one per line. The repo that is
# already there comes first: a new one is no help to somebody who has one.
print_ways_to_get_repo() {
  echo "  It is on this machine:  dotyard init --path <folder>"
  echo "  It is online:           dotyard init <git address or owner/repo>"
  echo "  You don't have one yet: dotyard init"
}

# Prints what is wrong with a folder that isn't a dotfiles repo, for messages.
#   $1: the folder
print_repo_folder_problem() {
  if [[ -L $1/config ]]; then
    echo "the config/ in that folder is a link, and dotyard only uses a real folder"
  elif [[ -e $1 ]]; then
    echo "that isn't a git repo with a config/ folder in it"
  else
    echo "that folder isn't there"
  fi
}

# Prints why there is no dotfiles repo, for messages, on one line. When dotyard knows no
# folder at all, print_ways_to_get_repo has what to do.
print_missing_repo_message() {
  local problem
  if [[ -z $DOTYARD_REPO ]]; then
    echo "dotyard doesn't know where your dotfiles repo is"
    return 0
  fi
  problem="$(print_repo_folder_problem "$DOTYARD_REPO")"
  if [[ -n $REPO_FROM_ENVIRONMENT ]]; then
    # init can't help here: the variable comes before what init saves.
    echo "DOTYARD_REPO is set to $DOTYARD_REPO, but $problem; correct it, or take it out of your shell's startup file"
  else
    echo "the repo setting is $DOTYARD_REPO, but $problem; correct it with: dotyard init --path <folder>"
  fi
}

# Stops the run with exit code 1 when there is no dotfiles repo, and says what to
# do. For commands that need one.
require_dotfiles_repo() {
  if ! dotfiles_repo_is_there; then
    log error "$(print_missing_repo_message)"
    if [[ -z $DOTYARD_REPO ]]; then
      print_ways_to_get_repo >&2
    fi
    exit 1
  fi
}
