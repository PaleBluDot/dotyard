# The wipe command: undoes everything dotyard set up on this machine.
#
# It first shows what would go. The dotfiles repo, config.yml and the log stay.

# true = unlink leaves config.yml as it is (wipe).
KEEP_CONFIG=false

# What wipe will do, before it asks. Fills PACKAGES_TO_REMOVE (packages to remove).
PACKAGES_TO_REMOVE=""
show_wipe_preview() {
  local tool package keep="" count=0
  PACKAGES_TO_REMOVE=""
  while IFS= read -r tool; do
    tool_is_used_here "$tool" || continue
    count=$((count + 1))
    package="$(print_tool_package "$tool")"
    if tool_is_required "$tool"; then
      keep="${keep:+$keep }$tool"
    elif tool_is_in_config "$tool" && [[ -n $package && $(_tool_installed "$tool") == true ]]; then
      PACKAGES_TO_REMOVE="${PACKAGES_TO_REMOVE:+$PACKAGES_TO_REMOVE, }$tool ($package)"
    fi
  done < <(list_manifest_tools)
  print_always ""
  print_always "Wipe: undo everything dotyard set up on this machine"
  print_always "  unlink:  all $count tools used on ${PLATFORM:-this platform} (links and system copies; backups go back)"
  print_always "  remove:  packages of the tools in config.yml: ${PACKAGES_TO_REMOVE:-none}"
  print_always "  keep:    required packages: ${keep:-none}"
  print_always "  remove:  dotyard's own link: ~/.local/bin/dotyard"
  print_always "  keep:    $(shorten_home_path "$DOTYARD_CONFIG"), everything in the repo, the log"
  print_always ""
}

# Last step: dotyard's own link. Nothing in the repo is touched, and
# config.yml stays (link sets up the same tools again).
remove_dotyard_link() {
  local src dest
  while IFS=$'\t' read -r src dest; do
    if [[ $(print_link_state "$src" "$HOME/$dest") == linked ]]; then
      run_cmd rm "$HOME/$dest"
      if [[ $DRY_RUN != true ]]; then
        log success "dotyard: removed ~/$dest"
      fi
    fi
  done < <(_self_links)
}

cmd_wipe() {
  require_manifest
  if [[ $# -gt 0 ]]; then
    log error "wipe takes no tool names (it undoes everything; unlink takes tools)"
    exit 2
  fi
  local -a tools=()
  local tool host answer failed=""
  while IFS= read -r tool; do
    if tool_is_used_here "$tool"; then
      tools+=("$tool")
    fi
  done < <(list_manifest_tools)
  show_wipe_preview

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
    write_to_log_file "INFO" "wipe confirmed"
  fi
  ask_sudo_password unlink ${tools[@]+"${tools[@]}"}

  KEEP_CONFIG=true
  for tool in ${tools[@]+"${tools[@]}"}; do
    SOMETHING_CHANGED=false
    # Packages only for the tools in config.yml (dotyard didn't install
    # the others), and never the required ones. Keep going when a package
    # can't be removed (pacman refuses packages others depend on): the
    # links still come out.
    if tool_is_in_config "$tool" && ! tool_is_required "$tool" && ! remove_tool_package "$tool"; then
      failed="${failed:+$failed, }$tool (package)"
    fi
    if ! remove_tool_clones "$tool"; then
      failed="${failed:+$failed, }$tool (clones)"
    fi
    if ! unlink_tool_configs "$tool"; then
      failed="${failed:+$failed, }$tool (links)"
    fi
    remove_old_folder_links "$tool"
  done
  remove_dotyard_link

  print_result ""
  if [[ -n $failed ]]; then
    print_result "wipe: done, with problems: $failed"
    print_result "      (packages others depend on stay installed; see the messages above)"
    exit 1
  fi
  if [[ $DRY_RUN == true ]]; then
    print_result "wipe: dry run, nothing changed"
  else
    print_result "wipe: done. Set up again with: $DOTYARD_FOLDER/dotyard link"
  fi
}
