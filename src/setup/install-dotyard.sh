# Installs dotyard itself.
#
# install_dotyard clones dotyard's repo and links the dotyard command, from
# curl | bash. The rest checks and repairs that link, and says how to put
# ~/.local/bin on PATH.

# The link dotyard always makes for itself: the command. The dotfiles
# command (~/.local/bin/dotfiles) belongs to the dotfiles repo's own script
# and is left alone.
_self_links() {
  printf '%s\t%s\n' "$DOTYARD_FOLDER/dotyard" ".local/bin/dotyard"
}

# Make (or repair) both self links. Returns 1 if one isn't in place.
_setup_self_links() {
  local src dest ok=true
  while IFS=$'\t' read -r src dest; do
    if ! create_symlink dotyard "$src" "$dest"; then
      ok=false
    fi
  done < <(_self_links)
  [[ $ok == true ]]
}

# Say how to put ~/.local/bin (the command's folder, on every OS) on PATH
# when it isn't. Changes no files. Once per run (first run and doctor both
# ask).
COMMAND_FOLDER_CHECKED=false
check_command_folder_on_path() {
  if [[ $COMMAND_FOLDER_CHECKED == true ]]; then
    return 0
  fi
  COMMAND_FOLDER_CHECKED=true
  local bin_dir="$HOME/.local/bin" shown="~/.local/bin"
  case ":$ORIGINAL_PATH:" in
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
  print_always "  export PATH=\"\$HOME/${shown#\~/}:\$PATH\""
}

# From curl | bash: put dotyard's repo in ~/.local/share/dotyard and link the
# command to it. An earlier install is brought up to date instead. Nothing
# else is set up: the user runs dotyard next.
install_dotyard() {
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/dotyard"
  local link="$HOME/.local/bin/dotyard"
  if ! command -v git >/dev/null 2>&1; then
    install_prerequisite git || true
    if [[ $DRY_RUN != true ]] && ! command -v git >/dev/null 2>&1; then
      log error "install: git is needed and couldn't be installed"
      exit 1
    fi
  fi
  # Checked before anything is downloaded: another dotyard is never replaced
  # without --force.
  if [[ -e $link || -L $link ]] && [[ $(readlink "$link" 2>/dev/null || true) != "$dir/dotyard" ]]; then
    if [[ ! -L $link || $FORCE != true ]]; then
      log error "install: $(shorten_home_path "$link") already exists and isn't this install; remove it first"
      exit 1
    fi
  fi
  if [[ -d $dir/.git ]]; then
    log info "install: updating $(shorten_home_path "$dir")"
    if ! run_cmd git -C "$dir" pull --ff-only; then
      log error "install: updating $(shorten_home_path "$dir") failed"
      exit 1
    fi
  elif [[ -e $dir ]]; then
    log error "install: $(shorten_home_path "$dir") exists and isn't a git clone; move it first"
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
  check_command_folder_on_path
  if [[ $DRY_RUN == true ]]; then
    log info "dry run: nothing was installed"
  else
    log success "dotyard is installed; run: dotyard doctor"
  fi
}

# doctor: the command link and PATH.
check_dotyard_command() {
  if [[ -z $DOTYARD_REPO ]]; then
    return 0
  fi
  local src dest state missing=false
  while IFS=$'\t' read -r src dest; do
    state="$(print_link_state "$src" "$HOME/$dest")"
    log debug "self link ~/$dest is $state"
    if [[ $state != linked ]]; then
      missing=true
    fi
  done < <(_self_links)

  if [[ $missing != true ]]; then
    report_passed_check "self link: $(_self_links | cut -f2 | sed 's|^|~/|' | paste -sd ' ' -)"
  elif _setup_self_links; then
    report_passed_check "self link: made (or would make, in a dry run)"
  else
    report_failed_check "self link: not in place (see above)"
  fi
  if set_up_git_signing; then
    report_passed_check "git signing: $GIT_SIGNING_HOW"
  fi
  check_command_folder_on_path
}
