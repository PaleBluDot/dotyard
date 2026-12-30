# The wipe command: undoes everything dotyard set up on this machine.
#
# It first shows what would go. The dotfiles repo, config.yml and the log stay.

# true = unlink leaves config.yml as it is (wipe).
KEEP_CONFIG=false

# What wipe will do, before it asks. Fills WIPE_REMOVE (packages to remove).
WIPE_REMOVE=""
_wipe_preview() {
  local tool package keep="" count=0
  WIPE_REMOVE=""
  while IFS= read -r tool; do
    _tool_is_used_here "$tool" || continue
    count=$((count + 1))
    package="$(tool_package "$tool")"
    if _tool_is_required "$tool"; then
      keep="${keep:+$keep }$tool"
    elif _tool_is_listed "$tool" && [[ -n $package && $(_tool_installed "$tool") == true ]]; then
      WIPE_REMOVE="${WIPE_REMOVE:+$WIPE_REMOVE, }$tool ($package)"
    fi
  done < <(manifest_tools)
  ui ""
  ui "Wipe: undo everything dotyard set up on this machine"
  ui "  unlink:  all $count tools used on ${PLATFORM:-this platform} (links and system copies; backups go back)"
  ui "  remove:  packages of the tools in config.yml: ${WIPE_REMOVE:-none}"
  ui "  keep:    required packages: ${keep:-none}"
  ui "  remove:  dotyard's own link: ~/.local/bin/dotyard"
  ui "  keep:    $(_tilde "$DOTYARD_CONFIG"), everything in the repo, the log"
  ui ""
}

# Last step: dotyard's own link. Nothing in the repo is touched, and
# config.yml stays (link sets up the same tools again).
_wipe_self() {
  local src dest
  while IFS=$'\t' read -r src dest; do
    if [[ $(_link_state "$src" "$HOME/$dest") == linked ]]; then
      run_cmd rm "$HOME/$dest"
      if [[ $DRY_RUN != true ]]; then
        log success "dotyard: removed ~/$dest"
      fi
    fi
  done < <(_self_links)
}

cmd_wipe() {
  _require_config
  if [[ $# -gt 0 ]]; then
    log error "wipe takes no tool names (it undoes everything; unlink takes tools)"
    exit 2
  fi
  local -a tools=()
  local tool host answer failed=""
  while IFS= read -r tool; do
    if _tool_is_used_here "$tool"; then
      tools+=("$tool")
    fi
  done < <(manifest_tools)
  _wipe_preview

  if [[ $DRY_RUN != true ]]; then
    host="$(uname -n)"   # uname (coreutils): minimal systems lack hostname
    host="${host%%.*}"
    if ! { true </dev/tty; } 2>/dev/null; then
      log error "wipe asks you to type the hostname to confirm, and there's no terminal; nothing changed"
      exit 1
    fi
    printf 'This removes the packages and links above. Type the hostname (%s) to continue: ' "$host" >/dev/tty
    read -r answer </dev/tty || answer=""
    if [[ $answer != "$host" ]]; then
      log warn "wipe: hostname didn't match; nothing changed"
      exit 1
    fi
    _log_to_file "INFO" "wipe confirmed"
  fi
  _require_sudo unlink ${tools[@]+"${tools[@]}"}

  KEEP_CONFIG=true
  for tool in ${tools[@]+"${tools[@]}"}; do
    CHANGED=false
    # Packages only for the tools in config.yml (dotyard didn't install
    # the others), and never the required ones. Keep going when a package
    # can't be removed (pacman refuses packages others depend on): the
    # links still come out.
    if _tool_is_listed "$tool" && ! _tool_is_required "$tool" && ! _remove_package "$tool"; then
      failed="${failed:+$failed, }$tool (package)"
    fi
    if ! _unclone_tool "$tool"; then
      failed="${failed:+$failed, }$tool (clones)"
    fi
    if ! _unlink_configs "$tool"; then
      failed="${failed:+$failed, }$tool (links)"
    fi
    _unlink_old_folder_link "$tool"
  done
  _wipe_self

  out ""
  if [[ -n $failed ]]; then
    out "wipe: done, with problems: $failed"
    out "      (packages others depend on stay installed; see the messages above)"
    exit 1
  fi
  if [[ $DRY_RUN == true ]]; then
    out "wipe: dry run, nothing changed"
  else
    out "wipe: done. Set up again with: $SCRIPT_DIR/dotyard link"
  fi
}
