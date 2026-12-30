# Finds the user's dotfiles repo and the folder dotyard itself is in.
#
# find_dotfiles_repo sets DOTYARD_REPO (the dotfiles repo), DOTYARD_FOLDER
# (dotyard's own folder), RUNNING_FROM_FILE (false when piped into bash), and
# the paths of its tools and hooks, and of the user's own settings.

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

# Sets DOTYARD_REPO to the first of these that is a dotfiles repo: dotyard's
# own folder, the repo that ~/.local/bin/dotfiles links to, and the suggested
# folder. Sets it to nothing when none of them has.
search_dotfiles_repo() {
  local old_command_link="$HOME/.local/bin/dotfiles" linked_repo=""
  DOTYARD_REPO=""
  # Piped into bash there is no own folder, and only dotyard gets installed.
  if [[ $RUNNING_FROM_FILE != true ]]; then
    log debug "DOTYARD_REPO not set and the script isn't running from a file (curl | bash?)"
    return 0
  fi
  if [[ -L $old_command_link && -e $old_command_link ]]; then
    linked_repo="$(folder_of_real_file "$old_command_link")" || linked_repo=""
  fi
  if folder_is_dotfiles_repo "$DOTYARD_FOLDER"; then
    DOTYARD_REPO="$DOTYARD_FOLDER"
    log debug "DOTYARD_REPO not set; using the script's folder: $DOTYARD_REPO"
  elif [[ -n $linked_repo ]] && folder_is_dotfiles_repo "$linked_repo"; then
    DOTYARD_REPO="$linked_repo"
    log debug "DOTYARD_REPO not set; using the repo ~/.local/bin/dotfiles links to: $DOTYARD_REPO"
  elif folder_is_dotfiles_repo "$SUGGESTED_REPO_DIR"; then
    DOTYARD_REPO="$SUGGESTED_REPO_DIR"
    log debug "DOTYARD_REPO not set; using the suggested folder: $DOTYARD_REPO"
  else
    log debug "DOTYARD_REPO not set and no dotfiles repo found"
  fi
}

# Finds dotyard's folder and the dotfiles repo, and sets every path that depends
# on them. A DOTYARD_REPO in the environment is used as it is.
find_dotfiles_repo() {
  # SELF_FILE is the file the user started. The launcher and the combined file
  # set it on their first lines. It is empty when dotyard is piped into bash.
  if [[ -n $SELF_FILE && -f $SELF_FILE ]]; then
    RUNNING_FROM_FILE=true
    DOTYARD_FOLDER="$(folder_of_real_file "$SELF_FILE")"
  fi

  if [[ -n ${DOTYARD_REPO:-} ]]; then
    log debug "DOTYARD_REPO from the environment: $DOTYARD_REPO"
    if [[ $RUNNING_FROM_FILE == true && ! -d $DOTYARD_REPO ]]; then
      log warn "DOTYARD_REPO is set to $DOTYARD_REPO, but that folder doesn't exist"
    fi
  else
    search_dotfiles_repo
  fi

  # In the repo: the folder with a folder or file for each tool, and the hooks.
  DOTYARD_TOOLS=""
  HOOKS_DIR=""
  if [[ -n $DOTYARD_REPO ]]; then
    DOTYARD_TOOLS="$DOTYARD_REPO/config"
    HOOKS_DIR="$DOTYARD_REPO/config/dotfiles/hooks"
  fi
  # Outside the repo, never committed: what this machine uses, config.yml, and
  # the user's changes to the manifests, dotyard.conf.
  CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotyard"
  DOTYARD_CONFIG="$CONFIG_DIR/config.yml"
  DOTYARD_CONF_FILE="$CONFIG_DIR/dotyard.conf"

  # Exported for the hooks.
  export DOTYARD_REPO DOTYARD_CONFIG
  log debug "DOTYARD_TOOLS: ${DOTYARD_TOOLS:-<none>} DOTYARD_CONFIG: $DOTYARD_CONFIG"
}
