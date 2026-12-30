# Finds the user's dotfiles repo and the folder dotyard itself is in.
#
# find_dotfiles_repo sets DOTYARD_REPO (the dotfiles repo), DOTYARD_FOLDER (dotyard's
# own folder), RUNNING_FROM_FILE (false from curl | bash), and the paths of the
# manifest, the hooks and config.yml.

# The real folder a file is in, following symlinks to it. Nothing (and
# false) when that folder doesn't exist.
folder_of_real_file() {
  local src="$1" target
  while [[ -L $src ]]; do
    target="$(readlink "$src")"
    case "$target" in
      /*) src="$target" ;;
      *)  src="$(dirname "$src")/$target" ;;
    esac
  done
  (cd "$(dirname "$src")" 2>/dev/null && pwd -P)
}

# DOTYARD_REPO is the dotfiles repo (config/). It comes from the environment
# when set. Otherwise: the folder this script lives in, following symlinks,
# then the repo ~/.local/bin/dotfiles links to, then SUGGESTED_REPO_DIR,
# each only when it has a manifest.yml.
# DOTYARD_FOLDER is the folder this script lives in, for its own command link.
# SELF_FILE is the file the user started. The launcher and the combined file
# set it on their first lines, because in here BASH_SOURCE would name this
# src/ file instead. It is empty from curl | bash.
DOTYARD_FOLDER=""
find_dotfiles_repo() {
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
    DOTYARD_REPO=""
    if [[ $RUNNING_FROM_FILE == true ]]; then
      local dir="" link="$HOME/.local/bin/dotfiles"
      if [[ -L $link && -e $link ]]; then
        dir="$(folder_of_real_file "$link")" || dir=""
      fi
      if [[ -f $DOTYARD_FOLDER/config/dotfiles/manifest.yml ]]; then
        DOTYARD_REPO="$DOTYARD_FOLDER"
        log debug "DOTYARD_REPO not set; using the script's folder: $DOTYARD_REPO"
      elif [[ -n $dir && -f $dir/config/dotfiles/manifest.yml ]]; then
        DOTYARD_REPO="$dir"
        log debug "DOTYARD_REPO not set; using the repo ~/.local/bin/dotfiles links to: $DOTYARD_REPO"
      elif [[ -f $SUGGESTED_REPO_DIR/config/dotfiles/manifest.yml ]]; then
        DOTYARD_REPO="$SUGGESTED_REPO_DIR"
        log debug "DOTYARD_REPO not set; using the suggested folder: $DOTYARD_REPO"
      else
        log debug "DOTYARD_REPO not set and no dotfiles repo found"
      fi
    else
      log debug "DOTYARD_REPO not set and the script isn't running from a file (curl | bash?)"
    fi
  fi

  # Two files: every tool (manifest.yml, in the repo), and what this machine
  # uses (config.yml, a real file in ~/.config/dotyard, never committed).
  if [[ -n $DOTYARD_REPO ]]; then
    DOTYARD_TOOLS="$DOTYARD_REPO/config/dotfiles/manifest.yml"
    HOOKS_DIR="$DOTYARD_REPO/config/dotfiles/hooks"
  else
    DOTYARD_TOOLS=""
    HOOKS_DIR=""
  fi
  CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotyard"
  DOTYARD_CONFIG="$CONFIG_DIR/config.yml"
  export DOTYARD_REPO DOTYARD_CONFIG
  log debug "DOTYARD_TOOLS: ${DOTYARD_TOOLS:-<none>} DOTYARD_CONFIG: $DOTYARD_CONFIG"
}
