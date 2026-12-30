# The [[clone]] section of a manifest: git repos that a tool needs.

# Checks one line of [[clone]]: repo = destination.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_clone() {
  find_clone_repo_mistake
  if [[ -z $LINE_MISTAKE ]]; then
    find_destination_mistake
  fi
}
