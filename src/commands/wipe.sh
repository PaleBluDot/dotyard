# The wipe command: undoes everything dotyard set up on this machine.
#
# It first shows what will go, and asks to type the name of the machine. The
# dotfiles repo, the repos in [[repos]], dotyard.conf and the log stay.

# What went wrong during the wipe, with commas between. Set by wipe_one_tool.
WIPE_PROBLEMS=""

# Shows what wipe will do.
#   $@: the tools used on this platform
show_wipe_preview() {
  local tool packages_of_tool required_tools="" packages_to_remove=""
  local fonts_to_remove own_repo_folder
  for tool in "$@"; do
    if tool_is_required "$tool"; then
      required_tools="${required_tools:+$required_tools }$tool"
      continue
    fi
    packages_of_tool="$(join_packages_to_remove "$tool")"
    if [[ -n $packages_of_tool ]]; then
      packages_to_remove="${packages_to_remove:+$packages_to_remove, }$tool ($packages_of_tool)"
    fi
  done
  fonts_to_remove="$(list_remembered_fonts | paste -sd ',' -)"
  print_always ""
  print_always "Wipe: undo everything dotyard set up on this machine"
  print_always "  unlink:  all $# tools used on ${PLATFORM:-this platform} (links and system copies; backups go back)"
  print_always "  remove:  packages that dotyard installed: ${packages_to_remove:-none}"
  if [[ -n $fonts_to_remove ]]; then
    print_always "  remove:  fonts that dotyard installed: ${fonts_to_remove//,/, }"
  fi
  print_always "  keep:    required packages: ${required_tools:-none}"
  print_always "  remove:  dotyard's own link: ~/.local/bin/dotyard"
  print_always "  keep:    $(shorten_home_path "$DOTYARD_CONFIG"), everything in the repo, the log"
  while IFS= read -r own_repo_folder; do
    if [[ -e $own_repo_folder ]]; then
      print_always "  keep:    your own repo in $(shorten_home_path "$own_repo_folder")"
    fi
  done <<<"$(list_own_repo_folders)"
  print_always ""
}

# Asks to type the name of the machine. Stops the run with exit code 1 when the
# answer is wrong or when there is no terminal.
confirm_wipe() {
  local machine_name answer
  # uname and not hostname, which small systems don't have.
  machine_name="$(uname -n)"
  # Without the domain.
  machine_name="${machine_name%%.*}"
  if ! has_terminal; then
    log error "wipe asks you to type the hostname to confirm, and there's no terminal; nothing changed"
    exit 1
  fi
  printf 'This removes the packages and links above. Type the hostname (%s) to continue: ' "$machine_name" >/dev/tty
  read -r answer </dev/tty || answer=""
  if [[ $answer != "$machine_name" ]]; then
    log warn "wipe: hostname didn't match; nothing changed"
    exit 1
  fi
  write_to_log_file "INFO" "wipe confirmed"
}

# Removes the package, clones and links of one tool. A step that fails doesn't
# stop the others: pacman, for example, keeps a package that others need, and
# the links still have to go. What failed is added to WIPE_PROBLEMS.
#   $1: the tool
wipe_one_tool() {
  local tool="$1" all_links_removed=true
  SOMETHING_CHANGED=false
  # Leaves the packages that dotyard didn't install.
  if ! tool_is_required "$tool" && ! remove_tool_package "$tool"; then
    WIPE_PROBLEMS="${WIPE_PROBLEMS:+$WIPE_PROBLEMS, }$tool (package)"
  fi
  if ! remove_tool_clones "$tool"; then
    WIPE_PROBLEMS="${WIPE_PROBLEMS:+$WIPE_PROBLEMS, }$tool (clones)"
  fi
  unlink_tool_configs "$tool" || all_links_removed=false
  remove_old_folder_links "$tool" || all_links_removed=false
  if [[ $all_links_removed == false ]]; then
    WIPE_PROBLEMS="${WIPE_PROBLEMS:+$WIPE_PROBLEMS, }$tool (links)"
  fi
}

# Removes the fonts that dotyard installed. What failed is added to WIPE_PROBLEMS.
wipe_fonts() {
  local font_name
  local -a font_names=()
  while IFS= read -r font_name; do
    font_names+=("$font_name")
  done < <(list_remembered_fonts)
  remove_fonts ${font_names[@]+"${font_names[@]}"}
  if [[ -n $FAILED_FONTS ]]; then
    WIPE_PROBLEMS="${WIPE_PROBLEMS:+$WIPE_PROBLEMS, }$FAILED_FONTS"
  fi
}

# Removes the link of the dotyard command, when it is this dotyard's link.
remove_dotyard_link() {
  if [[ $(print_link_state "$DOTYARD_FOLDER/dotyard" "$DOTYARD_COMMAND_LINK") != linked ]]; then
    return 0
  fi
  run_cmd rm "$DOTYARD_COMMAND_LINK"
  if [[ $DRY_RUN != true ]]; then
    log success "dotyard: removed $(shorten_home_path "$DOTYARD_COMMAND_LINK")"
  fi
}

# Runs dotyard wipe.
# Exit code: 1 when it wasn't confirmed or something failed, 2 for wrong
# arguments.
cmd_wipe() {
  local tool
  local -a tools_used_here=()
  require_manifest
  if [[ $# -gt 0 ]]; then
    log error "wipe takes no tool names (it undoes everything; unlink takes tools)"
    exit 2
  fi
  while IFS= read -r tool; do
    if tool_is_used_here "$tool"; then
      tools_used_here+=("$tool")
    fi
  done < <(list_manifest_tools)
  forget_fonts_that_are_gone
  show_wipe_preview ${tools_used_here[@]+"${tools_used_here[@]}"}
  if [[ $DRY_RUN != true ]]; then
    confirm_wipe
  fi
  ask_sudo_password unlink ${tools_used_here[@]+"${tools_used_here[@]}"}

  # dotyard.conf stays as it is, so that dotyard link sets up the same tools.
  KEEP_CONFIG=true
  for tool in ${tools_used_here[@]+"${tools_used_here[@]}"}; do
    wipe_one_tool "$tool"
  done
  wipe_fonts
  remove_dotyard_link

  print_result ""
  if [[ -n $WIPE_PROBLEMS ]]; then
    print_result "wipe: done, with problems: $WIPE_PROBLEMS"
    print_result "      (packages others depend on stay installed; see the messages above)"
    exit 1
  fi
  if [[ $DRY_RUN == true ]]; then
    print_result "wipe: dry run, nothing changed"
  else
    print_result "wipe: done. Set up again with: $DOTYARD_FOLDER/dotyard link"
  fi
}
