# The status command: shows what is installed and linked.
#
# A table of all tools, or the details of one. The tools themselves aren't
# changed.

# One line per tool used on this platform.
show_all_tools() {
  local tool installed linked width=4 unused=0
  # The first column is as wide as the longest tool name.
  while IFS= read -r tool; do
    if [[ ${#tool} -gt $width ]]; then
      width=${#tool}
    fi
  done < <(list_manifest_tools)
  print_result "$(printf '%-*s  %-9s %-10s %s' "$width" TOOL CONFIG INSTALLED LINKED)"
  while IFS= read -r tool; do
    if ! tool_is_used_here "$tool"; then
      unused=$((unused + 1))
      continue
    fi
    installed="$(_tool_installed "$tool")"
    linked="$(_tool_linked "$tool")"
    print_result "$(printf '%-*s  %-9s %-10s %s' "$width" "$tool" "$(print_config_list_of_tool "$tool")" "$installed" "$linked")"
  done < <(list_manifest_tools)
  if [[ $unused -gt 0 ]]; then
    print_result ""
    print_result "Not used on ${PLATFORM:-this platform}: $unused tools (dotyard status <tool> shows one)"
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    print_result "No config.yml yet: dotyard link <tool> (or dotyard) writes $(shorten_home_path "$DOTYARD_CONFIG")"
  fi
}

# Details for one tool.
show_one_tool() {
  local tool="$1"
  local command package src dest state shown installed linked first=true

  if ! tool_exists "$tool"; then
    log error "unknown tool: $tool (tools: $(join_manifest_tool_names))"
    exit 2
  fi

  print_result "$tool"
  if ! tool_is_used_here "$tool"; then
    print_result "  not used on ${PLATFORM:-this platform} ($(explain_why_not_used "$tool"))"
    return 0
  fi
  command="$(print_tool_command "$tool")"
  package="$(print_tool_package "$tool")"
  installed="$(_tool_installed "$tool")"
  linked="$(_tool_linked "$tool")"

  case "$(print_config_list_of_tool "$tool")" in
    required) print_result "  config:     required (config.yml)" ;;
    tools)    print_result "  config:     tools (config.yml)" ;;
    *)        print_result "  config:     not in config.yml (dotyard link $tool adds it)" ;;
  esac
  if [[ -n $package ]]; then
    print_result "  package:    $package (${PKG_MANAGER:-no package manager})"
  elif tool_has_hook "$tool"; then
    print_result "  package:    none here; the hook installs it, or says how"
  else
    print_result "  package:    none here (only checks that $command is there)"
  fi
  print_result "  command:    $command"
  if [[ $installed == true ]]; then
    print_result "  installed:  $(print_tool_location "$tool")"
    print_result "  version:    $(print_installed_version "$tool")"
  else
    print_result "  installed:  no"
  fi
  if tool_has_hook "$tool"; then
    print_result "  hook:       config/dotfiles/hooks/$tool.sh"
  fi
  if tool_has_high_priority "$tool"; then
    print_result "  priority:   high (installed before the others)"
  fi
  if [[ $linked == true && -z $(list_tool_links "$tool") ]]; then
    print_result "  links:      none"
    return 0
  fi
  print_result "  links:"
  while IFS=$'\t' read -r src dest; do
    if [[ $first != true ]]; then
      print_result ""
    fi
    first=false
    state="$(_tool_link_state "$tool" "$src" "$dest")"
    shown="$(shown_destination_path "$dest")"
    print_result "    source:   config/$src"
    set_link_kind "$src" "$dest"
    if [[ $LINK_IS_COPY == true ]]; then
      print_result "    copy:     $dest  (root-owned)"
    elif [[ $LINK_HAS_SECRETS == true ]]; then
      print_result "    filled:   $shown  (op inject)"
    else
      print_result "    symlink:  $shown"
    fi
    case "$state" in
      linked | linked-parent | injected | copied) ;;
      *) print_result "    problem:  $(describe_link_state "$state" "$(full_destination_path "$dest")")" ;;
    esac
  done < <(list_tool_links "$tool")
}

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
  fi
}
