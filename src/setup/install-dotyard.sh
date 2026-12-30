# Installs dotyard itself.
#
# _self_install clones dotyard's repo and links the dotyard command, from
# curl | bash. The rest checks and repairs that link, and says how to put
# ~/.local/bin on PATH.

# The link dotyard always makes for itself: the command. The dotfiles
# command (~/.local/bin/dotfiles) belongs to the dotfiles repo's own script
# and is left alone.
_self_links() {
  printf '%s\t%s\n' "$SCRIPT_DIR/dotyard" ".local/bin/dotyard"
}

# Make (or repair) both self links. Returns 1 if one isn't in place.
_setup_self_links() {
  local src dest ok=true
  while IFS=$'\t' read -r src dest; do
    if ! _link_path dotyard "$src" "$dest"; then
      ok=false
    fi
  done < <(_self_links)
  [[ $ok == true ]]
}

# Say how to put ~/.local/bin (the command's folder, on every OS) on PATH
# when it isn't. Changes no files. Once per run (first run and doctor both
# ask).
PATH_CHECKED=false
_path_check() {
  if [[ $PATH_CHECKED == true ]]; then
    return 0
  fi
  PATH_CHECKED=true
  local bin_dir="$HOME/.local/bin" shown="~/.local/bin"
  case ":$ORIG_PATH:" in
    *":$bin_dir:"*)
      log debug "$shown is on PATH"
      return 0
      ;;
  esac
  local file
  case "${SHELL##*/}" in
    zsh) file="~/.zshenv" ;;
    bash) file="~/.bashrc" ;;
    *) file="your shell's startup file" ;;
  esac
  log warn "$shown isn't on PATH, so the 'dotyard' command won't be found. Add this line to $file, then open a new terminal:"
  ui "  export PATH=\"\$HOME/${shown#\~/}:\$PATH\""
}

# From curl | bash: put dotyard's repo in ~/.local/share/dotyard and link the
# command to it. An earlier install is brought up to date instead. Nothing
# else is set up: the user runs dotyard next.
_self_install() {
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/dotyard"
  local link="$HOME/.local/bin/dotyard"
  if ! command -v git >/dev/null 2>&1; then
    _doctor_install git || true
    if [[ $DRY_RUN != true ]] && ! command -v git >/dev/null 2>&1; then
      log error "install: git is needed and couldn't be installed"
      exit 1
    fi
  fi
  # Checked before anything is downloaded: another dotyard is never replaced
  # without --force.
  if [[ -e $link || -L $link ]] && [[ $(readlink "$link" 2>/dev/null || true) != "$dir/dotyard" ]]; then
    if [[ ! -L $link || $FORCE != true ]]; then
      log error "install: $(_tilde "$link") already exists and isn't this install; remove it first"
      exit 1
    fi
  fi
  if [[ -d $dir/.git ]]; then
    log info "install: updating $(_tilde "$dir")"
    if ! run_cmd git -C "$dir" pull --ff-only; then
      log error "install: updating $(_tilde "$dir") failed"
      exit 1
    fi
  elif [[ -e $dir ]]; then
    log error "install: $(_tilde "$dir") exists and isn't a git clone; move it first"
    exit 1
  else
    run_cmd mkdir -p "$(dirname "$dir")"
    if ! run_cmd git clone "$SELF_REPO_URL" "$dir"; then
      log error "install: cloning $SELF_REPO_URL failed"
      exit 1
    fi
  fi
  run_cmd mkdir -p "$(dirname "$link")"
  run_cmd ln -sfn "$dir/dotyard" "$link"
  _path_check
  if [[ $DRY_RUN == true ]]; then
    log info "dry run: nothing was installed"
  else
    log success "dotyard is installed; run: dotyard doctor"
  fi
}

# doctor: the command link and PATH.
_doctor_self_links() {
  if [[ -z $DOTYARD_REPO ]]; then
    return 0
  fi
  local src dest state missing=false
  while IFS=$'\t' read -r src dest; do
    state="$(_link_state "$src" "$HOME/$dest")"
    log debug "self link ~/$dest is $state"
    if [[ $state != linked ]]; then
      missing=true
    fi
  done < <(_self_links)

  if [[ $missing != true ]]; then
    _check_ok "self link: $(_self_links | cut -f2 | sed 's|^|~/|' | paste -sd ' ' -)"
  elif _setup_self_links; then
    _check_ok "self link: made (or would make, in a dry run)"
  else
    _check_fail "self link: not in place (see above)"
  fi
  if _setup_git_signing; then
    _check_ok "git signing: $GIT_SIGNING_HOW"
  fi
  _path_check
}
