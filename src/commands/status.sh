# The status command: shows what is installed and linked.
#
# A table of all tools, or the details of one. It only reads: dotyard.conf stays as
# it is, also when it doesn't match the tools that are installed.

# Runs a check and prints true or false.
#   $@: the function to run, and its arguments
print_true_or_false() {
  if "$@"; then
    echo true
  else
    echo false
  fi
}

# Says whether the config of a tool is linked, for the table. Not when the repo has a config
# for it that dotyard doesn't link, which tool_is_linked doesn't look at.
#   $1: the tool
tool_config_is_linked() {
  tool_is_linked "$1" && [[ -z $(print_no_config_found_problem "$1") ]]
}

# Shows a table with every tool that is used on this platform.
show_all_tools() {
  local tool name_width=4 unused_count=0
  # Make the first column as wide as the longest name.
  while IFS= read -r tool; do
    if [[ ${#tool} -gt $name_width ]]; then
      name_width=${#tool}
    fi
  done < <(list_manifest_tools)

  print_result "$(printf '%-*s  %-9s %-10s %s' "$name_width" TOOL CONFIG INSTALLED LINKED)"
  while IFS= read -r tool; do
    if ! tool_is_used_here "$tool"; then
      unused_count=$((unused_count + 1))
      continue
    fi
    print_result "$(printf '%-*s  %-9s %-10s %s' "$name_width" "$tool" "$(print_config_list_of_tool "$tool")" \
      "$(print_true_or_false tool_is_installed "$tool")" "$(print_true_or_false tool_config_is_linked "$tool")")"
  done < <(list_manifest_tools)

  if [[ $unused_count -gt 0 ]]; then
    print_result ""
    print_result "Not used on ${PLATFORM:-this platform}: $unused_count tools (dotyard status <tool> shows one)"
  fi
  if [[ ! -e $DOTYARD_CONFIG ]]; then
    print_result "No dotyard.conf yet: dotyard link <tool> (or dotyard) writes $(shorten_home_path "$DOTYARD_CONFIG")"
  fi
}

# Shows the details of one tool.
#   $1: the tool. An unknown one stops the run with exit code 2.
show_one_tool() {
  local tool="$1"
  if ! tool_exists "$tool"; then
    log error "unknown tool: $tool (tools: $(join_manifest_tool_names))"
    exit 2
  fi
  print_result "$tool"
  if ! tool_is_used_here "$tool"; then
    print_result "  not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool"))"
    return 0
  fi
  show_tool_package "$tool"
  show_tool_hook "$tool"
  if tool_has_high_priority "$tool"; then
    print_result "  priority:   high (installed before the others)"
  fi
  show_tool_links "$tool"
}

# Shows the hook of a tool, when it has one.
#   $1: the tool
show_tool_hook() {
  local not_here=""
  set_tool_hook "$1"
  if [[ -z $HOOK_PATH ]]; then
    return 0
  fi
  if ! tool_has_hook "$1"; then
    not_here=" (not for ${PLATFORM:-this platform})"
  fi
  print_result "  hook:       $(shorten_home_path "$HOOK_PATH")$not_here"
}

# Shows where a tool is in dotyard.conf, its package, its command, and what is
# installed.
#   $1: the tool
show_tool_package() {
  local tool="$1" tool_command_name
  tool_command_name="$(print_tool_command "$tool")"
  set_tool_package "$tool"
  case "$(print_config_list_of_tool "$tool")" in
    required) print_result "  config:     required (dotyard.conf)" ;;
    tools) print_result "  config:     tools (dotyard.conf)" ;;
    *) print_result "  config:     not in dotyard.conf (dotyard link $tool adds it)" ;;
  esac
  if [[ -n $TOOL_PACKAGE ]]; then
    print_result "  package:    $TOOL_PACKAGE ($TOOL_PACKAGE_MANAGER)"
  elif tool_has_hook "$tool"; then
    print_result "  package:    none here; the hook installs it, or says how"
  else
    print_result "  package:    none here (only checks that $tool_command_name is there)"
  fi
  print_result "  command:    $tool_command_name"
  if tool_is_installed "$tool"; then
    print_result "  installed:  $(print_tool_location "$tool")"
    print_result "  version:    $(print_installed_version "$tool")"
  else
    print_result "  installed:  no"
  fi
}

# Shows the links of a tool, and what is wrong with them.
#   $1: the tool
show_tool_links() {
  local tool="$1" source destination shown_destination is_first_link=true
  if [[ -z $(list_tool_links "$tool") ]]; then
    print_result "  links:      none"
    return 0
  fi
  print_result "  links:"
  while IFS=$'\t' read -r source destination; do
    # An empty line between two links.
    if [[ $is_first_link != true ]]; then
      print_result ""
    fi
    is_first_link=false
    shown_destination="$(shown_destination_path "$destination")"
    print_result "    source:   config/$source"
    # Sets LINK_STATE, and what kind of link it is.
    set_link_state "$source" "$destination"
    log debug "$tool: $shown_destination is $LINK_STATE"
    if [[ $LINK_IS_COPY == true ]]; then
      print_result "    copy:     $destination  (root-owned)"
    elif [[ $LINK_HAS_SECRETS == true ]]; then
      print_result "    filled:   $shown_destination  (from your password manager)"
    else
      print_result "    symlink:  $shown_destination"
    fi
    if ! link_state_is_good "$LINK_STATE"; then
      print_result "    problem:  $(describe_link_state "$LINK_STATE" "$(full_destination_path "$destination")")"
    fi
  done < <(list_tool_links "$tool")
}

# Runs dotyard status.
#   $1: a tool, or nothing for all of them
# Exit code: 2 for wrong arguments.
cmd_status() {
  require_manifest
  if [[ $# -gt 1 ]]; then
    log error "status takes at most one tool (got: $*)"
    exit 2
  fi
  if [[ $# -eq 1 ]]; then
    show_one_tool "$1"
  else
    show_all_tools
    show_unmanaged_config_folders
  fi
}
