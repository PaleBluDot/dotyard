# Shows what the setup screen is going to do, and asks one question to go on. The yes
# covers everything in the summary, also the user's own files and folders that are in
# the way of a link.
#
# Nothing is changed here.

# The tools in each line of the summary, with commas between. Set by
# sort_tools_into_setup_plan.
PLAN_TO_INSTALL=""
PLAN_TO_LINK=""
PLAN_TO_RUN_HOOK=""
PLAN_TO_REMOVE=""    # unlink, and remove the package that dotyard installed
PLAN_TO_UNLINK=""    # only unlink: dotyard didn't install a package for it
PLAN_TO_REQUIRE=""   # not required yet
PLAN_TO_ADD=""       # only their name goes in dotyard.conf
PLAN_TO_TAKE_OFF=""  # only their name goes off dotyard.conf: removed outside dotyard

# What is in the way of the links, one line of text for each. Set by
# sort_tools_into_setup_plan.
PLAN_TO_BACK_UP=""   # files and folders that are moved to a backup
PLAN_TO_REPLACE=""   # links to something else, and system files
PLAN_TO_DELETE=""    # files that --force replaces without a backup
PLAN_IN_THE_WAY=""   # what stays, so that the tool can't be linked

# The tools and fonts that need root for a package or a system file, with commas between.
# Set by sort_tools_into_setup_plan and add_fonts_to_plan.
PLAN_NEEDS_ROOT=""

# Says whether a tool has a clone that isn't there yet.
#   $1: the tool
tool_misses_a_clone() {
  local destination
  # The first part of each line is the address of the repo.
  while IFS=$'\t' read -r _ destination; do
    if [[ ! -d $HOME/$destination/.git ]]; then
      return 0
    fi
  done < <(list_tool_clones "$1")
  return 1
}

# Adds what is in the way of one link to the summary. It has to say what
# link/create-symlink.sh and link/system-files.sh are going to do.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
add_obstacle_to_plan() {
  local destination_path="$3" shown_path backup_path
  if [[ $3 != /* ]]; then
    destination_path="$HOME/$3"
  fi
  # Linking stops at these two and touches nothing: the source isn't there, or the
  # destination is in the dotfiles repo, through a linked folder.
  if [[ ! -e $(config_source_path "$2") ]] || is_inside_dotfiles_repo "$(dirname "$destination_path")"; then
    return 0
  fi
  shown_path="$(shorten_home_path "$destination_path")"
  # Linking stops at this one too. The summary has a part of its own for it.
  if is_line_in_list "$shown_path" "$FILES_WAITING_FOR_MANAGER$FILES_WAITING_FOR_PROGRAM"; then
    return 0
  fi
  backup_path="$destination_path$BACKUP_SUFFIX"
  set_link_state "$2" "$3"
  case "$LINK_STATE" in
    differs)
      PLAN_TO_REPLACE+="$shown_path (backup in $SYSTEM_BACKUP_DIR)"$'\n'
      ;;
    hidden)
      PLAN_TO_REPLACE+="$shown_path (if it is there: only root can see that; backup in $SYSTEM_BACKUP_DIR)"$'\n'
      ;;
    elsewhere | broken)
      PLAN_TO_REPLACE+="$shown_path (a link to $(readlink "$destination_path"))"$'\n'
      ;;
    file | folder)
      if [[ $LINK_STATE == file && $FORCE == true ]]; then
        PLAN_TO_DELETE+="$shown_path"$'\n'
      elif [[ $LINK_STATE == folder && ($LINK_IS_COPY == true || $LINK_HAS_SECRETS == true) ]]; then
        PLAN_IN_THE_WAY+="$shown_path (a folder)"$'\n'
      elif [[ $LINK_STATE == folder ]] && { is_home_or_config_folder "$destination_path" ||
        ! check_folder_is_without_dotfiles_repo "$1" "$destination_path"; }; then
        PLAN_IN_THE_WAY+="$shown_path (this folder has to stay)"$'\n'
      elif [[ -e $backup_path || -L $backup_path ]]; then
        PLAN_IN_THE_WAY+="$shown_path (an old $(basename "$backup_path") is there too)"$'\n'
      else
        PLAN_TO_BACK_UP+="$shown_path"$'\n'
      fi
      ;;
  esac
}

# Puts one picked tool in the lines of the summary where it belongs.
#   $1: its place in SETUP_TOOLS
add_picked_tool_to_plan() {
  local tool="${SETUP_TOOLS[$1]}" has_work=false needs_root=false changes_system_files=false
  local source destination
  # Before add_obstacle_to_plan, which uses the files that wait. Also for a tool that
  # is linked: its source can have a new secret in it.
  add_new_secrets_of_tool "$tool"
  set_tool_package "$tool"
  if [[ -n $TOOL_PACKAGE && ${SETUP_IS_INSTALLED[$1]} != true ]]; then
    PLAN_TO_INSTALL+="${PLAN_TO_INSTALL:+, }$tool"
    has_work=true
    if package_manager_uses_root "$TOOL_PACKAGE_MANAGER"; then
      needs_root=true
    fi
  fi
  if system_files_would_change "$tool" link; then
    changes_system_files=true
    needs_root=true
  fi
  if [[ $changes_system_files == true || ${SETUP_IS_LINKED[$1]} != true ]] || tool_misses_a_clone "$tool"; then
    PLAN_TO_LINK+="${PLAN_TO_LINK:+, }$tool"
    has_work=true
    while IFS=$'\t' read -r source destination; do
      add_obstacle_to_plan "$tool" "$source" "$destination"
    done < <(list_tool_links "$tool")
  fi
  if tool_has_hook "$tool"; then
    PLAN_TO_RUN_HOOK+="${PLAN_TO_RUN_HOOK:+, }$tool"
    has_work=true
  fi
  if [[ ${SETUP_IS_REQUIRED[$1]} == true ]] && ! tool_is_required "$tool"; then
    PLAN_TO_REQUIRE+="${PLAN_TO_REQUIRE:+, }$tool"
    has_work=true
  fi
  if [[ $has_work != true && ${SETUP_WAS_IN_CONFIG[$1]} != true ]]; then
    PLAN_TO_ADD+="${PLAN_TO_ADD:+, }$tool"
  fi
  if [[ $needs_root == true ]]; then
    PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }$tool"
  fi
}

# Puts one tool that was switched off in the lines of the summary where it belongs.
#   $1: its place in SETUP_TOOLS
# Sets: SETUP_REMOVES_PACKAGE for the tool.
add_unpicked_tool_to_plan() {
  local tool="${SETUP_TOOLS[$1]}" needs_root=false manager
  if [[ -n $(join_packages_to_remove "$tool") ]]; then
    SETUP_REMOVES_PACKAGE[$1]=true
    PLAN_TO_REMOVE+="${PLAN_TO_REMOVE:+, }$tool"
    # The first part of each line is the package manager.
    while read -r manager _; do
      if package_manager_uses_root "$manager"; then
        needs_root=true
      fi
    done <<<"$(list_remembered_packages "$tool")"
  else
    PLAN_TO_UNLINK+="${PLAN_TO_UNLINK:+, }$tool"
  fi
  if [[ $needs_root == true ]] || system_files_would_change "$tool" unlink; then
    PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }$tool"
  fi
}

# Fills the PLAN_ variables from the lists in setup-screen.sh, and NEW_SECRETS and the two
# FILES_WAITING_FOR_ variables from link/allow-secrets.sh.
sort_tools_into_setup_plan() {
  local index
  load_used_secrets
  NEW_SECRETS=""
  FILES_WAITING_FOR_MANAGER=""
  FILES_WAITING_FOR_PROGRAM=""
  PLAN_TO_INSTALL=""
  PLAN_TO_LINK=""
  PLAN_TO_RUN_HOOK=""
  PLAN_TO_REMOVE=""
  PLAN_TO_UNLINK=""
  PLAN_TO_REQUIRE=""
  PLAN_TO_ADD=""
  PLAN_TO_TAKE_OFF=""
  PLAN_TO_BACK_UP=""
  PLAN_TO_REPLACE=""
  PLAN_TO_DELETE=""
  PLAN_IN_THE_WAY=""
  PLAN_NEEDS_ROOT=""
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      add_picked_tool_to_plan "$index"
    elif [[ ${SETUP_WAS_IN_CONFIG[index]} == true ]]; then
      add_unpicked_tool_to_plan "$index"
    elif is_line_in_list "${SETUP_TOOLS[index]}" "$REMOVED_TOOL_NAMES"; then
      PLAN_TO_TAKE_OFF+="${PLAN_TO_TAKE_OFF:+, }${SETUP_TOOLS[index]}"
    fi
  done
}

# Prints one line of the summary. Nothing when there is nothing in it.
#   $1: what will be done
#   $2: what it is done for
print_setup_plan_line() {
  if [[ -n $2 ]]; then
    print_on_terminal "$(printf '  %-24s %s' "$1:" "$2")"
  fi
}

# Prints one line of the summary with tools. With more than ten it has the number and
# the first ten; -v shows them all.
#   $1: what will be done
#   $2: the tools, with commas between
print_setup_plan_tools() {
  local shown_tools="$2"
  local -a tools=()
  # One array item per word.
  read -r -a tools <<<"${2//,/}"
  if note_is_too_long "${#tools[@]}"; then
    shown_tools="${#tools[@]}: $(join_names_for_note "${tools[@]}")"
  fi
  print_setup_plan_line "$1" "$shown_tools"
}

# Prints one part of the summary with files and folders, each on a line of its own.
# Nothing when there are none. They are the user's own, so none is left out.
#   $1: what will be done
#   $2: the lines
print_setup_plan_paths() {
  local line
  if [[ -z $2 ]]; then
    return 0
  fi
  print_on_terminal "  $1:"
  while IFS= read -r line; do
    if [[ -n $line ]]; then
      print_on_terminal "    $line"
    fi
  done <<<"$2"
}

# Shows the summary.
# Exit code: 1 when there is nothing to do, after saying so.
show_setup_plan() {
  local old_config=""
  # There is only an old config to take over as long as there is no dotyard.conf.
  if [[ -n $OLD_CONFIG_ORIGIN ]]; then
    old_config="$OLD_CONFIG_ORIGIN ($(describe_imported_tools))"
  fi
  sort_tools_into_setup_plan
  # After the line above, which empties PLAN_NEEDS_ROOT. The fonts can add to it.
  add_fonts_to_plan
  add_own_repos_to_plan
  if [[ -z $PLAN_TO_INSTALL$PLAN_TO_LINK$PLAN_TO_RUN_HOOK$PLAN_TO_REMOVE$PLAN_TO_UNLINK$PLAN_TO_REQUIRE$PLAN_TO_ADD$PLAN_TO_TAKE_OFF$NEW_SECRETS$FILES_WAITING_FOR_MANAGER$FILES_WAITING_FOR_PROGRAM$old_config$PICKED_SHELL$PICKED_PASSWORD_MANAGER$PICKED_GIT_NAME$PICKED_GIT_EMAIL$PLAN_FONTS_TO_INSTALL$PLAN_FONTS_TO_REMOVE$PLAN_FONTS_TO_SAVE$PLAN_FONTS_TO_TAKE_OFF$PLAN_REPOS_TO_CLONE ]]; then
    print_always ""
    if [[ -n $PLAN_REPOS_IN_THE_WAY$PLAN_REPOS_INCOMPLETE ]]; then
      print_own_repos_left_alone
      print_always "The rest is already the way you want it; nothing changed."
    else
      print_always "Everything is already the way you want it; nothing changed."
    fi
    return 1
  fi
  print_on_terminal ""
  print_on_terminal "This will happen:"
  print_setup_plan_tools "install" "$PLAN_TO_INSTALL"
  print_setup_plan_tools "link" "$PLAN_TO_LINK"
  print_setup_plan_tools "run your hook" "$PLAN_TO_RUN_HOOK"
  # What is removed is always shown in full.
  print_setup_plan_line "unlink and remove" "$PLAN_TO_REMOVE"
  print_setup_plan_line "only unlink" "$PLAN_TO_UNLINK"
  print_setup_plan_tools "make required" "$PLAN_TO_REQUIRE"
  print_setup_plan_tools "add to dotyard.conf" "$PLAN_TO_ADD"
  print_setup_plan_line "take off dotyard.conf" "$PLAN_TO_TAKE_OFF${PLAN_TO_TAKE_OFF:+ (not installed any more)}"
  print_setup_plan_line "take over settings from" "$old_config"
  print_login_shell_plan
  print_font_plan
  print_password_manager_plan
  print_git_identity_plan
  print_git_signing_plan
  print_own_repo_plan
  print_setup_plan_paths "move to $BACKUP_SUFFIX and replace" "$PLAN_TO_BACK_UP"
  print_setup_plan_paths "replace" "$PLAN_TO_REPLACE"
  print_setup_plan_paths "delete without a backup" "$PLAN_TO_DELETE"
  print_setup_plan_paths "in the way, so not linked" "$PLAN_IN_THE_WAY"
  print_setup_plan_paths "get from your password manager" "$NEW_SECRETS"
  print_setup_plan_paths "not filled in until you set password_manager in dotyard.conf" "$FILES_WAITING_FOR_MANAGER"
  print_setup_plan_paths "not filled in until $MISSING_PASSWORD_PROGRAM is installed" "$FILES_WAITING_FOR_PROGRAM"
}

# Asks whether to go on, also with --force. Not in a dry run, which changes nothing. The
# yes also counts for the new secrets in the summary, so they aren't asked about again.
# Exit code: 1 when the answer is no.
confirm_setup_plan() {
  if [[ $DRY_RUN != true ]]; then
    print_on_terminal ""
    ask_yes_or_no "Go on?" || return 1
  fi
  remember_new_secrets
}
