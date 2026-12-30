# Asks before dotyard gets a secret for a file that it didn't get for that file before.
#
# The dotfiles repo says which secrets go in which file, and somebody else can have made
# or changed it. So the user sees each new one, and says yes once for all of them. Only
# the references are shown and remembered, never a value.
#
# Each line in the lists below is one secret in one file:
#   secret://Private/GitHub/token -> ~/.config/gh/hosts.yml

# The secrets that this machine has used before, or that the user said yes to.
USED_SECRETS_FILE="$LOG_DIR/used-secrets"

# The lines of that file, and what was allowed in this run. Set by load_used_secrets.
USED_SECRETS=""

# The secrets that aren't in USED_SECRETS. Set by the two add_new_secrets_ functions.
NEW_SECRETS=""

# The secrets that weren't allowed in this run, so that there is no second question.
REFUSED_SECRETS=""

# Reads the file into USED_SECRETS, once in a run.
load_used_secrets() {
  if [[ -z $USED_SECRETS && -r $USED_SECRETS_FILE ]]; then
    USED_SECRETS="$(<"$USED_SECRETS_FILE")"$'\n'
  fi
}

# Adds the new secrets of one file to NEW_SECRETS. None when dotyard isn't going to fill
# in the file: it is up to date, or it needs a password manager that isn't chosen.
#   $1: the full path of the source
#   $2: the destination, a path in the home folder
add_new_secrets_of_file() {
  local source_path="$1" destination="$2" piece secret_line
  if [[ $FORCE != true ]] &&
    filled_file_has_source "$HOME/$destination" "$(calculate_sha256 <"$source_path")"; then
    return 0
  fi
  if file_has_secret_references "$source_path" &&
    ! list_has_word "$PASSWORD_MANAGERS" "$(print_password_manager)"; then
    return 0
  fi
  # A file with a mistake in it isn't filled in. create_file_with_secrets says why.
  read_file_with_references "$source_path" || return 0
  for piece in "${FILE_PIECES[@]}"; do
    if [[ $piece != reference:* ]]; then
      continue
    fi
    secret_line="${piece#reference:} -> ~/$destination"
    if ! is_line_in_list "$secret_line" "$USED_SECRETS$REFUSED_SECRETS$NEW_SECRETS"; then
      NEW_SECRETS+="$secret_line"$'\n'
    fi
  done
}

# Adds the new secrets of all files of a tool to NEW_SECRETS.
#   $1: the tool
add_new_secrets_of_tool() {
  local source destination
  while IFS=$'\t' read -r source destination; do
    set_link_kind "$source" "$destination"
    if [[ $LINK_HAS_SECRETS == true ]]; then
      add_new_secrets_of_file "$(config_source_path "$source")" "$destination"
    fi
  done < <(list_tool_links "$1")
}

# Remembers that the user allowed NEW_SECRETS. A dry run only does that for itself.
remember_new_secrets() {
  if [[ -z $NEW_SECRETS ]]; then
    return 0
  fi
  USED_SECRETS+="$NEW_SECRETS"
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  # umask 077: only the user can read it. In a subshell, so that it doesn't count for
  # other files.
  if ! mkdir -p "$LOG_DIR" 2>/dev/null ||
    ! (umask 077 && printf '%s' "$NEW_SECRETS" >>"$USED_SECRETS_FILE") 2>/dev/null; then
    log warn "can't write $(shorten_home_path "$USED_SECRETS_FILE"), so dotyard asks about these secrets again next time"
  fi
}

# Shows NEW_SECRETS and asks once whether to get them. --force and a dry run only show
# them. Without a terminal the answer is no.
ask_about_new_secrets() {
  local title="Your dotfiles repo asks for these secrets, for these files"
  local question="Get these secrets and put them in these files?"
  # The yes to the summary of setup only counts for the secrets that were in it, and
  # those aren't new any more.
  local YES_COVERS_ALL_QUESTIONS=false
  if [[ $FORCE != true && $DRY_RUN != true ]] && has_terminal; then
    print_setup_plan_paths "$title" "$NEW_SECRETS"
  else
    show_file_names "$title:"$'\n'"${NEW_SECRETS%$'\n'}"
  fi
  if [[ $FORCE == true ]]; then
    remember_new_secrets
  elif [[ $DRY_RUN == true ]]; then
    log info "dry run, would ask: $question"
    remember_new_secrets
  elif ask_yes_or_no "$question"; then
    remember_new_secrets
  else
    REFUSED_SECRETS+="$NEW_SECRETS"
  fi
}

# Checks that the user allows every secret in a file. Asks about the new ones, together
# with those of the other tools of this run.
#   $1: the tool
#   $2: the full path of the source
#   $3: the destination, a path in the home folder
# Exit code: 1 when one isn't allowed, after saying so.
check_secrets_are_allowed() {
  local tool="$1" selected_tool
  load_used_secrets
  NEW_SECRETS=""
  add_new_secrets_of_file "$2" "$3"
  if [[ -n $NEW_SECRETS ]]; then
    for selected_tool in ${SELECTED_TOOLS[@]+"${SELECTED_TOOLS[@]}"}; do
      # dotyard add can have names in this list that aren't a tool yet.
      if tool_exists "$selected_tool"; then
        add_new_secrets_of_tool "$selected_tool"
      fi
    done
    ask_about_new_secrets
  fi
  if [[ $REFUSED_SECRETS == *" -> ~/$3"$'\n'* ]]; then
    log warn "$tool: left ~/$3 alone, because its new secrets weren't allowed; run dotyard link $tool on a terminal to be asked again"
    return 1
  fi
}
