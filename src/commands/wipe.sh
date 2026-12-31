# The wipe command: undoes everything dotyard set up on this machine.
#
# It first shows what will go, and asks to type the name of the machine. The
# dotfiles repo, the repos in [[repos]], dotyard.conf and the log stay.

# What is still there after the wipe, one per line, with the reason.
WIPE_LEFTOVERS=""

# Shows what wipe will do.
#   $1: the tools that are archived or gone from the repo, with commas between
#   $2 and on: the tools used on this platform
show_wipe_preview() {
  local left_behind_names="$1"
  shift
  local tool packages_of_tool required_tools="" packages_to_remove=""
  local fonts_to_remove own_repo_folder
  for tool in "$@"; do
    if tool_is_required "$tool"; then
      required_tools="${required_tools:+$required_tools }$tool"
    fi
  done
  # Not quoted on purpose: one word for each tool.
  for tool in $(list_remembered_tools); do
    if tool_is_required "$tool"; then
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
  if [[ -n $left_behind_names ]]; then
    print_always "  unlink:  anything left of tools that aren't in config/ any more: $left_behind_names"
  fi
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

# Puts the packages of the required tools in REQUIRED_PACKAGES, so that they stay.
set_required_packages() {
  local tool
  while IFS= read -r tool; do
    if [[ -n $tool ]]; then
      set_tool_package "$tool"
      REQUIRED_PACKAGES+=" $TOOL_PACKAGE"
    fi
  done <<<"$REQUIRED_TOOL_NAMES"
}

# Removes the packages that dotyard remembers, apart from the ones of required tools. Also
# when the tool is archived or gone from the repo. Goes through them again as long as
# that helps: a package can stay only until another one that needs it is gone.
# Adds what stays to WIPE_LEFTOVERS.
wipe_packages() {
  local tool leftovers_before="none yet" leftovers=""
  # Not the record itself: when that can't be written, it never becomes empty.
  while [[ $leftovers != "$leftovers_before" ]]; do
    leftovers_before="$leftovers"
    # Only what the last time left counts.
    leftovers=""
    # Not quoted on purpose: one word for each tool.
    for tool in $(list_remembered_tools); do
      if tool_is_required "$tool"; then
        continue
      fi
      # Leaves the packages that are in [[packages]] too.
      if ! remove_tool_package "$tool"; then
        leftovers+="$tool: not all of its packages could be removed; see the messages above"$'\n'
      fi
      if [[ -n $PACKAGES_KEPT_FOR_OTHERS ]]; then
        leftovers+="$tool: the package $PACKAGES_KEPT_FOR_OTHERS, because other packages need it"$'\n'
      fi
    done
    # A dry run removes nothing, so a second time shows the same.
    if [[ $DRY_RUN == true ]]; then
      break
    fi
  done
  WIPE_LEFTOVERS+="$leftovers"
}

# Removes the clones and links of one tool. A step that fails doesn't stop the others.
# Adds what stays to WIPE_LEFTOVERS.
#   $1: the tool
wipe_clones_and_links() {
  local tool="$1" all_links_removed=true clone_that_stays
  if ! remove_tool_clones "$tool"; then
    WIPE_LEFTOVERS+="$tool: not all of its clones could be removed; see the messages above"$'\n'
  fi
  while IFS= read -r clone_that_stays; do
    if [[ -n $clone_that_stays ]]; then
      WIPE_LEFTOVERS+="$tool: the clone $clone_that_stays"$'\n'
    fi
  done <<<"$CLONES_THAT_STAY"
  unlink_tool_configs "$tool" || all_links_removed=false
  remove_old_folder_links "$tool" || all_links_removed=false
  name_backups_of_old_folders "$tool"
  if [[ $all_links_removed == false ]]; then
    WIPE_LEFTOVERS+="$tool: not all of its links and system files could be removed; see the messages above"$'\n'
  fi
}

# Removes the fonts that dotyard installed. What failed is added to WIPE_LEFTOVERS.
wipe_fonts() {
  local font_name
  local -a font_names=()
  while IFS= read -r font_name; do
    font_names+=("$font_name")
  done < <(list_remembered_fonts)
  remove_fonts ${font_names[@]+"${font_names[@]}"}
  if [[ -n $FAILED_FONTS ]]; then
    WIPE_LEFTOVERS+="$FAILED_FONTS: couldn't be removed; see the messages above"$'\n'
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

# Says at the end how it went, and names what is still there.
# Exit code: 1 when there is something.
report_wipe() {
  local leftover
  print_result ""
  # Not in the list below, and no reason for exit code 1: they can be the user's own.
  if [[ -n $BACKUPS_THAT_STAY ]]; then
    print_result "wipe: these can be your files from before dotyard, and they stay: $BACKUPS_THAT_STAY"
  fi
  if [[ -n $WIPE_LEFTOVERS ]]; then
    if [[ $DRY_RUN == true ]]; then
      # Not surely: a package can go after all, once the ones that need it are gone.
      print_result "wipe: dry run, nothing changed. This can stay:"
    else
      print_result "wipe: finished, but this stays:"
    fi
    while IFS= read -r leftover; do
      if [[ -n $leftover ]]; then
        print_result "  - $leftover"
      fi
    done <<<"$WIPE_LEFTOVERS"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    print_result "wipe: dry run, nothing changed"
  else
    print_result "wipe: done. Set up again with: $DOTYARD_FOLDER/dotyard link"
  fi
}

# Runs dotyard wipe.
# Exit code: 1 when it wasn't confirmed or something stays, 2 for wrong
# arguments.
cmd_wipe() {
  local tool left_behind_names=""
  local -a tools_used_here=() left_behind_tools=()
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
  while IFS= read -r tool; do
    # load_manifest leaves these tools out, so this wasn't read yet.
    load_shipped_manifest "$tool" || true
    left_behind_tools+=("$tool")
    left_behind_names+="${left_behind_names:+, }$tool"
  done < <(list_left_behind_tools)
  forget_fonts_that_are_gone
  set_required_packages
  show_wipe_preview "$left_behind_names" ${tools_used_here[@]+"${tools_used_here[@]}"}
  if [[ $DRY_RUN != true ]]; then
    confirm_wipe
  fi
  ask_sudo_password unlink ${tools_used_here[@]+"${tools_used_here[@]}"}

  # dotyard.conf stays as it is, so that dotyard link sets up the same tools.
  KEEP_CONFIG=true
  wipe_packages
  for tool in ${tools_used_here[@]+"${tools_used_here[@]}"} ${left_behind_tools[@]+"${left_behind_tools[@]}"}; do
    wipe_clones_and_links "$tool"
  done
  wipe_fonts
  remove_dotyard_link

  # The whole run ends with this exit code.
  report_wipe || exit 1
}
