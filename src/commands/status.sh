# The status command: shows what is installed and linked.
#
# A table of all tools, or the details of one. The tools themselves aren't
# changed.

# One line per tool used on this platform.
_status_all() {
  local tool installed linked width=4 unused=0
  # The first column is as wide as the longest tool name.
  while IFS= read -r tool; do
    if [[ ${#tool} -gt $width ]]; then
      width=${#tool}
    fi
  done < <(manifest_tools)
  out "$(printf '%-*s  %-9s %-10s %s' "$width" TOOL CONFIG INSTALLED LINKED)"
  while IFS= read -r tool; do
    if ! _tool_is_used_here "$tool"; then
      unused=$((unused + 1))
      continue
    fi
    installed="$(_tool_installed "$tool")"
    linked="$(_tool_linked "$tool")"
    out "$(printf '%-*s  %-9s %-10s %s' "$width" "$tool" "$(_tool_listed_as "$tool")" "$installed" "$linked")"
  done < <(manifest_tools)
  if [[ $unused -gt 0 ]]; then
    out ""
    out "Not used on ${PLATFORM:-this platform}: $unused tools (dotyard status <tool> shows one)"
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    out "No config.yml yet: dotyard link <tool> (or dotyard) writes $(_tilde "$DOTYARD_CONFIG")"
  fi
}

# Details for one tool.
_status_tool() {
  local tool="$1"
  local command package src dest state shown installed linked first=true

  if ! _tool_exists "$tool"; then
    log error "unknown tool: $tool (tools: $(_tool_names))"
    exit 2
  fi

  out "$tool"
  if ! _tool_is_used_here "$tool"; then
    out "  not used on ${PLATFORM:-this platform} ($(_not_used_reason "$tool"))"
    return 0
  fi
  command="$(tool_command "$tool")"
  package="$(tool_package "$tool")"
  installed="$(_tool_installed "$tool")"
  linked="$(_tool_linked "$tool")"

  case "$(_tool_listed_as "$tool")" in
    required) out "  config:     required (config.yml)" ;;
    tools)    out "  config:     tools (config.yml)" ;;
    *)        out "  config:     not in config.yml (dotyard link $tool adds it)" ;;
  esac
  if [[ -n $package ]]; then
    out "  package:    $package (${PKG_MANAGER:-no package manager})"
  elif _tool_has_hook "$tool"; then
    out "  package:    none here; the hook installs it, or says how"
  else
    out "  package:    none here (only checks that $command is there)"
  fi
  out "  command:    $command"
  if [[ $installed == true ]]; then
    out "  installed:  $(_tool_location "$tool")"
    out "  version:    $(_tool_installed_version "$tool")"
  else
    out "  installed:  no"
  fi
  if _tool_has_hook "$tool"; then
    out "  hook:       config/dotfiles/hooks/$tool.sh"
  fi
  if _tool_is_high "$tool"; then
    out "  priority:   high (installed before the others)"
  fi
  if [[ $linked == true && -z $(tool_links "$tool") ]]; then
    out "  links:      none"
    return 0
  fi
  out "  links:"
  while IFS=$'\t' read -r src dest; do
    if [[ $first != true ]]; then
      out ""
    fi
    first=false
    state="$(_tool_link_state "$tool" "$src" "$dest")"
    shown="$(_dest_shown "$dest")"
    out "    source:   config/$src"
    _link_flags_get "$src" "$dest"
    if [[ $LINK_COPY == true ]]; then
      out "    copy:     $dest  (root-owned)"
    elif [[ $LINK_INJECT == true ]]; then
      out "    filled:   $shown  (op inject)"
    else
      out "    symlink:  $shown"
    fi
    case "$state" in
      linked | linked-parent | injected | copied) ;;
      *) out "    problem:  $(_link_state_text "$state" "$(_dest_path "$dest")")" ;;
    esac
  done < <(tool_links "$tool")
}

cmd_status() {
  _require_config
  if [[ $# -gt 1 ]]; then
    log error "status takes at most one tool (got: $*)"
    exit 2
  fi
  if [[ $# -eq 1 ]]; then
    _status_tool "$1"
  else
    _status_all
  fi
}
