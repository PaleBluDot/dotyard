# Links a tool's configs from the dotfiles repo into place.
#
# link_tool_configs handles a whole tool and create_symlink one link. A file that is in
# the way is backed up first, after asking. Folders with private files are
# kept readable only by the user.

# Link one src/dest pair from manifest.yml. Returns 1 when the link isn't
# in place afterwards.
create_link() {
  local tool="$1" src="$2" dest="$3"
  if [[ -z $src || -z $dest ]]; then
    log error "$tool: a link in manifest.yml is missing its source or dest"
    return 1
  fi
  set_link_kind "$src" "$dest"
  if [[ $LINK_IS_COPY == true ]]; then
    install_system_file "$tool" "$src" "$dest"
  elif [[ $LINK_HAS_SECRETS == true ]]; then
    create_file_with_secrets "$tool" "$(config_source_path "$src")" "$dest"
  else
    create_symlink "$tool" "$(config_source_path "$src")" "$dest"
  fi
}

# Folders (under $HOME) that must stay owner-only: the 1Password CLI
# refuses to run when ~/.config/op is readable by others ("permissions are
# too broad"). A link into one creates it as 700, or tightens it to 700.
PRIVATE_FOLDERS=(".config/op")

# File mode as octal digits (755). stat differs: GNU -c, BSD/macOS -f.
print_file_permissions() {
  stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"
}

# "true" when a dest's folder is one of PRIVATE_FOLDERS.
_private_parent() {
  local dir="$1" private
  for private in "${PRIVATE_FOLDERS[@]}"; do
    if [[ $dir == "$HOME/$private" ]]; then
      echo true
      return 0
    fi
  done
  echo false
}

# Make a private folder 700 when it already exists with a wider mode.
restrict_private_folder() {
  local tool="$1" dir="$2"
  if [[ $(_private_parent "$dir") == true && -d $dir && ! -L $dir && $(print_file_permissions "$dir") != 700 ]]; then
    run_cmd chmod 700 "$dir"
    if [[ $DRY_RUN != true ]]; then
      log success "$tool: set $(shorten_home_path "$dir") to 700 (owner-only)"
    fi
  fi
}

# Link a full source path to a dest under $HOME, with all the conflict
# handling (plan Section 10). Also used for dotyard's own links.
create_symlink() {
  local tool="$1" src_path="$2" dest="$3"
  local dest_path state shown target
  dest_path="$HOME/$dest"
  shown="~/$dest"

  if [[ ! -e $src_path ]]; then
    log error "$tool: source ${src_path#"$DOTYARD_REPO"/} doesn't exist"
    return 1
  fi

  state="$(print_link_state "$src_path" "$dest_path")"
  # Dry run: the old folder link above dest would have been replaced by an
  # empty real folder, so dest would be missing (see replace_folder_links).
  if [[ $DRY_RUN == true ]] && is_under_replaced_folder_link "$dest_path"; then
    state=missing
  fi
  log debug "$tool: $shown is $state"
  restrict_private_folder "$tool" "$(dirname "$dest_path")"

  if [[ $state == linked ]]; then
    log success "$tool: already linked: $shown"
    if [[ $VERBOSE == true ]]; then
      print_result "$(ls -ld "$dest_path")"
    fi
    return 0
  fi
  if [[ $state == linked-parent ]]; then
    target="$(nearest_linked_parent "$dest_path")"
    log success "$tool: already linked: $shown (through the linked folder $(shorten_home_path "$target"))"
    if [[ $VERBOSE == true ]]; then
      print_result "$(ls -ld "$target")"
    fi
    return 0
  fi

  # If the folder dest sits in is really inside the repo (through a linked
  # folder), whatever is there is the repo's own file: moving, deleting or
  # adding to it would change the repo. The folder decides, not dest
  # itself: an old symlink pointing into the repo can still be replaced.
  if is_inside_dotfiles_repo "$(dirname "$dest_path")" &&
    ! { [[ $DRY_RUN == true ]] && is_under_replaced_folder_link "$dest_path"; }; then
    log error "$tool: $shown is inside the repo (through $(shorten_home_path "$(nearest_linked_parent "$dest_path")")); not touching it"
    return 1
  fi

  case "$state" in
    missing) ;;
    file)
      if [[ $FORCE == true ]]; then
        log warn "$tool: --force: replacing the real file $shown, no backup"
        run_cmd rm -f "$dest_path"
      else
        if [[ -e $dest_path$BACKUP_SUFFIX || -L $dest_path$BACKUP_SUFFIX ]]; then
          log error "$tool: $shown is a real file, and an old backup $shown$BACKUP_SUFFIX is in the way; check it, delete it, then run link again"
          return 1
        fi
        if [[ $DRY_RUN == true ]]; then
          log info "dry run, would ask: back up $shown to $shown$BACKUP_SUFFIX and link it?"
        elif ! ask_yes_or_no "$tool: $shown is a real file. Back it up to $shown$BACKUP_SUFFIX and link it?"; then
          log warn "$tool: left $shown alone"
          return 1
        fi
        run_cmd mv "$dest_path" "$dest_path$BACKUP_SUFFIX"
        if [[ $DRY_RUN != true ]]; then
          log warn "$tool: backup made: $shown$BACKUP_SUFFIX (delete it once you're sure)"
        fi
      fi
      ;;
    folder)
      if [[ $FORCE != true ]]; then
        log warn "$tool: $shown is a real folder; left it alone (--force replaces it, with no backup)"
        return 1
      fi
      log warn "$tool: --force: deleting the real folder $shown, no backup"
      run_cmd rm -rf "$dest_path"
      ;;
    elsewhere | broken)
      target="$(readlink "$dest_path")"
      if [[ $FORCE != true ]]; then
        if [[ $DRY_RUN == true ]]; then
          log info "dry run, would ask: replace the symlink $shown (now -> $target)?"
        elif ! ask_yes_or_no "$tool: $shown links to $target. Replace it?"; then
          log warn "$tool: left $shown alone"
          return 1
        fi
      fi
      if [[ $DRY_RUN != true ]]; then
        log info "$tool: replacing the symlink $shown (was -> $target)"
      fi
      run_cmd rm -f "$dest_path"
      ;;
  esac

  if [[ $(_private_parent "$(dirname "$dest_path")") == true && ! -e $(dirname "$dest_path") ]]; then
    run_cmd mkdir -p -m 700 "$(dirname "$dest_path")"
  else
    run_cmd mkdir -p "$(dirname "$dest_path")"
  fi
  run_cmd ln -s "$src_path" "$dest_path"
  if [[ $DRY_RUN != true ]]; then
    log success "$tool: linked $shown -> ${src_path#"$DOTYARD_REPO"/}"
    if [[ $VERBOSE == true ]]; then
      print_result "$(ls -ld "$dest_path")"
    fi
  fi
}

# Link one tool's configs and clone its repos. Returns 1 when a link isn't
# in place.
link_tool_configs() {
  local tool="$1" src dest repo ok=true
  replace_folder_links "$tool"
  while IFS=$'\t' read -r src dest; do
    if ! create_link "$tool" "$src" "$dest"; then
      ok=false
    fi
  done < <(list_tool_links "$tool")
  # Clones often go inside a linked folder (~/.config/zsh/oh-my-zsh), so
  # only clone once every link is in place.
  if [[ $ok == true ]]; then
    while IFS=$'\t' read -r repo dest; do
      if ! clone_repo "$tool" "$repo" "$dest"; then
        ok=false
      fi
    done < <(list_tool_clones "$tool")
  fi
  [[ $ok == true ]]
}
