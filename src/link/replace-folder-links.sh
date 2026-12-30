# Replaces an old link to a whole config folder with a real folder.
#
# Needed when a tool used to link its whole folder and now links only parts of
# it. Otherwise the new links would end up inside the dotfiles repo.

# A tool that used to link its whole folder (~/.config/aether -> config/aether)
# and now links parts of it: the old folder link is replaced by a real folder,
# or the new links would land inside the repo. Clones that were made through
# the old folder link (~/.config/zsh/oh-my-zsh, really config/zsh/oh-my-zsh)
# are moved out of the repo into the real folder, so they aren't left
# behind in the repo or cloned a second time.
REPLACED_FOLDER_LINKS=""   # folder links replaced (or, in a dry run, that would have been)
replace_folder_links() {
  local tool="$1" src dest parent target repo cdest old new moves moved skip
  while IFS=$'\t' read -r src dest; do
    [[ $dest == /* || -z $dest ]] && continue
    parent="$(dirname "$HOME/$dest")"
    [[ $'\n'$REPLACED_FOLDER_LINKS$'\n' == *$'\n'"$parent"$'\n'* ]] && continue
    if [[ -L $parent ]]; then
      target="$(resolve_symlinks "$parent")"
      if [[ $target == "$(resolve_symlinks "$DOTYARD_REPO/config/$tool")" ]]; then
        # Clones under the folder. One inside another (a plugin inside
        # oh-my-zsh) moves along with it, so it isn't moved on its own.
        moves=""
        while IFS=$'\t' read -r repo cdest; do
          new="$HOME/$cdest"
          [[ $new == "$parent"/* ]] || continue
          old="$target/${new#"$parent"/}"
          [[ -d $old/.git ]] || continue
          skip=false
          while IFS=$'\t' read -r moved _; do
            [[ -n $moved && $old == "$moved"/* ]] && skip=true
          done <<<"$moves"
          [[ $skip == true ]] && continue
          # Only what git ignores: never move something the repo tracks.
          git -C "$DOTYARD_REPO" check-ignore -q "$old" 2>/dev/null || continue
          moves+="$old"$'\t'"$new"$'\n'
        done < <(list_tool_clones "$tool")
        run_cmd rm "$parent"
        run_cmd mkdir -p "$parent"
        REPLACED_FOLDER_LINKS+="$parent"$'\n'
        if [[ $DRY_RUN != true ]]; then
          log info "$tool: $(shorten_home_path "$parent") linked the whole folder; it's a real folder now, with links and copies inside"
        fi
        while IFS=$'\t' read -r old new; do
          [[ -z $old ]] && continue
          run_cmd mkdir -p "$(dirname "$new")"
          run_cmd mv "$old" "$new"
          if [[ $DRY_RUN != true ]]; then
            log info "$tool: moved the clone ${old#"$(resolve_symlinks "$DOTYARD_REPO")"/} out of the repo to $(shorten_home_path "$new")"
          fi
        done <<<"$moves"
      fi
    fi
  done < <(list_tool_links "$tool")
}

# True when path is under a folder link that replace_folder_links replaced. In
# a dry run the link is still there, so such a path looks like it's inside
# the repo; it isn't once the folder is real.
is_under_replaced_folder_link() {
  local path="$1" folder
  while IFS= read -r folder; do
    [[ -n $folder && $path == "$folder"/* ]] && return 0
  done <<<"$REPLACED_FOLDER_LINKS"
  return 1
}

# unlink, wipe: an old whole-folder link (~/.config/zsh -> config/zsh) from
# before the tool linked files inside it. manifest.yml doesn't list it any
# more, so unlink_tool_configs wouldn't remove it.
remove_old_folder_links() {
  local tool="$1" src dest parent done_list=""
  while IFS=$'\t' read -r src dest; do
    [[ $dest == /* || -z $dest ]] && continue
    parent="$(dirname "$HOME/$dest")"
    [[ $'\n'$done_list$'\n' == *$'\n'"$parent"$'\n'* ]] && continue
    done_list+="$parent"$'\n'
    if [[ -L $parent && $(resolve_symlinks "$parent") == "$(resolve_symlinks "$DOTYARD_REPO/config/$tool")" ]]; then
      SOMETHING_CHANGED=true
      run_cmd rm "$parent"
      if [[ $DRY_RUN != true ]]; then
        log success "$tool: unlinked the old folder link $(shorten_home_path "$parent")"
      fi
    fi
  done < <(list_tool_links "$tool")
}
