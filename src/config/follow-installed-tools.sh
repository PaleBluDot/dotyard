# Keeps config.yml matching what is really installed.
#
# A tool installed or removed outside dotyard is added to config.yml or taken
# off it. The list from the end of the last run shows what changed since then.

# config.yml lists the tools installed here: one installed outside dotyard
# goes into tools:, one removed outside dotyard comes off. INSTALLED_TOOLS_FILE
# remembers what was installed at the end of the last run, so a tool added
# to the file by hand (not installed yet: link installs it) isn't mistaken
# for one that was removed. Names that aren't tools used here, and which
# list a tool is in, are left as they are.
INSTALLED_TOOLS_FILE="$LOG_DIR/installed"
INSTALLED_TOOLS_KNOWN=false

# "name" is one of the lines in $2.
is_line_in_list() {
  [[ $'\n'$2$'\n' == *$'\n'"$1"$'\n'* ]]
}

# The tools used here that are installed now, one per line.
list_installed_tools() {
  local tool
  while IFS= read -r tool; do
    if tool_is_used_here "$tool" && tool_is_installed "$tool"; then
      echo "$tool"
    fi
  done < <(list_manifest_tools)
}

match_config_to_installed_tools() {
  if [[ $MACHINE_CONFIG_LOADED != true || -z $DOTYARD_TOOLS || ! -f $DOTYARD_TOOLS ]]; then
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG && $DRY_RUN != true ]]; then
    return 0
  fi
  INSTALLED_TOOLS_KNOWN=true
  local now before="" have_state=false name required="" used="" added="" dropped=""
  now="$(list_installed_tools)"
  if [[ -f $INSTALLED_TOOLS_FILE ]]; then
    have_state=true
    before="$(<"$INSTALLED_TOOLS_FILE")"
  fi
  # Listed but not installed: removed outside dotyard when it was
  # installed last time (or there's no last time yet); otherwise added by
  # hand, and kept for link to install.
  local list kept
  for list in required used; do
    kept=""
    while IFS= read -r name; do
      [[ -n $name ]] || continue
      if tool_exists "$name" && tool_is_used_here "$name" && ! is_line_in_list "$name" "$now" &&
        { [[ $have_state != true ]] || is_line_in_list "$name" "$before"; }; then
        dropped="${dropped:+$dropped }$name"
        continue
      fi
      kept+="$name"$'\n'
    done <<<"$(if [[ $list == required ]]; then printf '%s' "$REQUIRED_TOOL_NAMES"; else printf '%s' "$OTHER_TOOL_NAMES"; fi)"
    if [[ $list == required ]]; then required="$kept"; else used="$kept"; fi
  done
  # Installed but not listed: into tools:.
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    if ! is_line_in_list "$name" "$required$used"; then
      used+="$name"$'\n'
      added="${added:+$added }$name"
    fi
  done <<<"$now"

  if [[ -n $added || -n $dropped ]]; then
    if [[ $DRY_RUN == true ]]; then
      [[ -z $added ]] || log info "dry run, config.yml: would add (installed here): $added"
      [[ -z $dropped ]] || log info "dry run, config.yml: would take off (not installed): $dropped"
    elif write_config_tool_lists "$required" "$used"; then
      [[ -z $added ]] || log info "config.yml: added (installed here): $added"
      [[ -z $dropped ]] || log info "config.yml: took off (not installed any more): $dropped"
    else
      return 0
    fi
    REQUIRED_TOOL_NAMES="$required"
    OTHER_TOOL_NAMES="$used"
  fi
  save_installed_tools "$now"
}

# Write INSTALLED_TOOLS_FILE (not in a dry run). No argument: look again, with a
# fresh package list (the run may have installed or removed packages).
save_installed_tools() {
  if [[ $DRY_RUN == true || ${INSTALLED_TOOLS_KNOWN:-} != true ]]; then
    return 0
  fi
  local now
  if [[ $# -gt 0 ]]; then
    now="$1"
  else
    load_pacman_packages
    now="$(list_installed_tools)"
  fi
  if mkdir -p "$(dirname "$INSTALLED_TOOLS_FILE")" 2>/dev/null; then
    printf '%s\n' "$now" >"$INSTALLED_TOOLS_FILE" 2>/dev/null || true
  fi
}
