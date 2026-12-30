# Keeps config.yml matching what is really installed.
#
# A tool installed or removed outside dotyard is added to config.yml or taken
# off it. The list from the end of the last run shows what changed since then.

# config.yml lists the tools installed here: one installed outside dotyard
# goes into tools:, one removed outside dotyard comes off. INSTALLED_STATE
# remembers what was installed at the end of the last run, so a tool added
# to the file by hand (not installed yet: link installs it) isn't mistaken
# for one that was removed. Names that aren't tools used here, and which
# list a tool is in, are left as they are.
INSTALLED_STATE="$LOG_DIR/installed"
SYNC_READY=false

# "name" is one of the lines in $2.
_in_lines() {
  [[ $'\n'$2$'\n' == *$'\n'"$1"$'\n'* ]]
}

# The tools used here that are installed now, one per line.
_installed_now() {
  local tool
  while IFS= read -r tool; do
    if _tool_is_used_here "$tool" && _tool_is_installed "$tool"; then
      echo "$tool"
    fi
  done < <(manifest_tools)
}

_config_sync() {
  if [[ $MACHINE_LOADED != true || -z $DOTYARD_TOOLS || ! -f $DOTYARD_TOOLS ]]; then
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG && $DRY_RUN != true ]]; then
    return 0
  fi
  SYNC_READY=true
  local now before="" have_state=false name required="" used="" added="" dropped=""
  now="$(_installed_now)"
  if [[ -f $INSTALLED_STATE ]]; then
    have_state=true
    before="$(<"$INSTALLED_STATE")"
  fi
  # Listed but not installed: removed outside dotyard when it was
  # installed last time (or there's no last time yet); otherwise added by
  # hand, and kept for link to install.
  local list kept
  for list in required used; do
    kept=""
    while IFS= read -r name; do
      [[ -n $name ]] || continue
      if _tool_exists "$name" && _tool_is_used_here "$name" && ! _in_lines "$name" "$now" &&
        { [[ $have_state != true ]] || _in_lines "$name" "$before"; }; then
        dropped="${dropped:+$dropped }$name"
        continue
      fi
      kept+="$name"$'\n'
    done <<<"$(if [[ $list == required ]]; then printf '%s' "$CFG_REQUIRED"; else printf '%s' "$CFG_USED"; fi)"
    if [[ $list == required ]]; then required="$kept"; else used="$kept"; fi
  done
  # Installed but not listed: into tools:.
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    if ! _in_lines "$name" "$required$used"; then
      used+="$name"$'\n'
      added="${added:+$added }$name"
    fi
  done <<<"$now"

  if [[ -n $added || -n $dropped ]]; then
    if [[ $DRY_RUN == true ]]; then
      [[ -z $added ]] || log info "dry run, config.yml: would add (installed here): $added"
      [[ -z $dropped ]] || log info "dry run, config.yml: would take off (not installed): $dropped"
    elif _config_write "$required" "$used"; then
      [[ -z $added ]] || log info "config.yml: added (installed here): $added"
      [[ -z $dropped ]] || log info "config.yml: took off (not installed any more): $dropped"
    else
      return 0
    fi
    CFG_REQUIRED="$required"
    CFG_USED="$used"
  fi
  _installed_state_save "$now"
}

# Write INSTALLED_STATE (not in a dry run). No argument: look again, with a
# fresh package list (the run may have installed or removed packages).
_installed_state_save() {
  if [[ $DRY_RUN == true || ${SYNC_READY:-} != true ]]; then
    return 0
  fi
  local now
  if [[ $# -gt 0 ]]; then
    now="$1"
  else
    pkg_cache_load
    now="$(_installed_now)"
  fi
  if mkdir -p "$(dirname "$INSTALLED_STATE")" 2>/dev/null; then
    printf '%s\n' "$now" >"$INSTALLED_STATE" 2>/dev/null || true
  fi
}
