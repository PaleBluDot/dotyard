# Removes a tool's links and puts the backed-up files back.

# Remove one link and put its .bak back if there is one.
_unlink_one() {
  local tool="$1" src="$2" dest="$3"
  local src_path dest_path state shown
  if [[ $dest == /* ]]; then
    _uncopy_path "$tool" "$src" "$dest"
    return
  fi
  src_path="$(_src_path "$src")"
  dest_path="$HOME/$dest"
  shown="~/$dest"
  state="$(_tool_link_state "$tool" "$src" "$dest")"
  log debug "$tool: $shown is $state"

  case "$state" in
    injected | symlink)
      run_cmd rm "$dest_path"
      if [[ $DRY_RUN != true ]]; then
        log success "$tool: removed $shown (dotyard link fills it in again)"
      fi
      ;;
    linked)
      run_cmd rm "$dest_path"
      if [[ -e $dest_path$BACKUP_SUFFIX || -L $dest_path$BACKUP_SUFFIX ]]; then
        run_cmd mv "$dest_path$BACKUP_SUFFIX" "$dest_path"
        if [[ $DRY_RUN != true ]]; then
          log success "$tool: unlinked $shown and restored the backup"
        fi
      elif [[ $DRY_RUN != true ]]; then
        log success "$tool: unlinked $shown"
      fi
      ;;
    linked-parent)
      log error "$tool: $shown is linked through the folder $(_tilde "$(_linked_parent "$dest_path")"); unlink that folder instead"
      return 1
      ;;
    missing)
      log info "$tool: $shown isn't linked; nothing to do"
      ;;
    *)
      log warn "$tool: $shown isn't a link to the repo ($(_link_state_text "$state" "$dest_path")); left it alone"
      ;;
  esac
}

# Unlink one tool's configs. Returns 1 on failure.
_unlink_configs() {
  local tool="$1" src dest ok=true i
  local -a pairs=()
  while IFS= read -r src; do
    pairs+=("$src")
  done < <(tool_links "$tool")
  # Last link first: the reverse of linking (a .path unit is switched off
  # before the service it starts is removed).
  for ((i = ${#pairs[@]} - 1; i >= 0; i--)); do
    IFS=$'\t' read -r src dest <<<"${pairs[i]}"
    if ! _unlink_one "$tool" "$src" "$dest"; then
      ok=false
    fi
  done
  [[ $ok == true ]]
}
