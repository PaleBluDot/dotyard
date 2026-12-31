# Puts all configs of one tool in place, and clones the repos it needs.

# Puts one config of a tool in place: as a link, as a copy owned by
# root, or filled in from 1Password.
#   $1: the tool
#   $2: the source, a path in config/
#   $3: the destination
# Exit code: 1 when it isn't in place afterwards.
create_link() {
  local tool="$1" source="$2" destination="$3"
  if [[ -z $source || -z $destination ]]; then
    log error "$tool: a link is missing its source or its destination"
    return 1
  fi
  set_link_kind "$source" "$destination"
  if [[ $LINK_IS_COPY == true ]]; then
    install_system_file "$tool" "$source" "$destination"
  elif [[ $LINK_HAS_SECRETS == true ]]; then
    create_file_with_secrets "$tool" "$(config_source_path "$source")" "$destination"
  else
    create_symlink "$tool" "$(config_source_path "$source")" "$destination"
  fi
}

# Prints that a tool has a config in the repo, but at none of the paths that dotyard links,
# and names those paths. Nothing when one of them is there, or when it links nothing here.
#   $1: the tool
print_no_config_found_problem() {
  local tool="$1" source missing_paths=""
  # A default link is never missing. Asked first, because status does this for every tool.
  if tool_field_equals "$tool" SOURCE_link "" || [[ ! -e $DOTYARD_REPO/config/$tool ]] ||
    ! tool_is_used_here "$tool"; then
    return 0
  fi
  while IFS=$'\t' read -r source _; do
    # Without links there is one empty line.
    if [[ -z $source || -e $DOTYARD_REPO/config/$source ]]; then
      return 0
    fi
    missing_paths+="${missing_paths:+, }config/$source"
  done <<<"$(list_wanted_links "$tool")"
  echo "$tool: nothing is linked. Your repo has config/$tool, but dotyard looked for: $missing_paths. Rename your file to one of those, or put its own name under [[$tool.link]] in dotyard.conf"
}

# Puts all configs of a tool in place and clones its repos. Warns about a config that isn't
# linked, and about secrets in it that aren't filled in.
#   $1: the tool
# Exit code: 1 when something isn't in place afterwards.
link_tool_configs() {
  local tool="$1" source destination repo no_config_problem link_count=0 all_in_place=true
  replace_folder_links "$tool" || return 1
  # One that fails doesn't stop the others.
  while IFS=$'\t' read -r source destination; do
    link_count=$((link_count + 1))
    if ! create_link "$tool" "$source" "$destination"; then
      all_in_place=false
      continue
    fi
    set_unfilled_secrets_problem "$tool" "$source" "$destination"
    if [[ -n $UNFILLED_SECRETS_PROBLEM ]]; then
      log warn "$UNFILLED_SECRETS_PROBLEM"
    fi
  done < <(list_tool_links "$tool")
  if [[ $link_count -eq 0 ]]; then
    no_config_problem="$(print_no_config_found_problem "$tool")"
    if [[ -n $no_config_problem ]]; then
      log warn "$no_config_problem"
    fi
  fi

  # Clones often go inside a folder that a link has to make first.
  if [[ $all_in_place != true ]]; then
    return 1
  fi
  while IFS=$'\t' read -r repo destination; do
    clone_repo "$tool" "$repo" "$destination" || all_in_place=false
  done < <(list_tool_clones "$tool")
  [[ $all_in_place == true ]]
}
