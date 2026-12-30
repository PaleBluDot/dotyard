# Writes the first config.yml from what the machine already used.
#
# It starts from the old dotfiles script's config.yml, or the older config.yaml.
# Those files are only read.

# No config.yml yet: write it from what this machine already used. First
# choice is the dotfiles script's own ~/.config/dotfiles/config.yml, which is
# only read, never changed. Then the older config.yaml with enabled:/locked:
# per tool (enabled = used here, locked = required), from the working tree or
# from git. Neither = a new machine: empty lists. Either way match_config_to_installed_tools
# then lists only what's installed here.
create_first_config() {
  if [[ -z $DOTYARD_REPO ]]; then
    return 0
  fi
  local shown
  shown="$(shorten_home_path "$CONFIG_DIR")"
  if [[ -f $DOTYARD_CONFIG ]]; then
    return 0
  fi

  local old="" from="" rev dump=""
  local theirs="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/config.yml"
  if [[ -f $theirs ]]; then
    dump="$(yq eval '(.required // [] | .[] | "R\t" + (. | tostring)),
      (.tools // [] | .[] | "U\t" + (. | tostring)),
      (.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "G\t" + .key + "\t" + (.value | tostring))' "$theirs" 2>/dev/null)" || dump=""
    from="$(shorten_home_path "$theirs")"
  elif [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    old="$(cat "$DOTYARD_REPO/config/dotfiles/config.yaml")"
    from="config/dotfiles/config.yaml"
  elif command -v git >/dev/null 2>&1 &&
    rev="$(git -C "$DOTYARD_REPO" log -1 --diff-filter=D --format=%h -- config/dotfiles/config.yaml 2>/dev/null)" && [[ -n $rev ]]; then
    old="$(git -C "$DOTYARD_REPO" show "$rev^:config/dotfiles/config.yaml" 2>/dev/null)" || old=""
    from="config.yaml from git (before $rev)"
  fi

  local line kind a b required="" used="" settings=""
  if [[ -n $old ]]; then
    dump="$(yq eval '(.packages // {} | to_entries | .[] | select(.value.enabled == true) |
        ((select(.value.locked == true) | "R\t" + .key), (select(.value.locked != true) | "U\t" + .key))),
      (.settings // {} | to_entries | .[] | select((.value | tag) != "!!null") | "G\t" + .key + "\t" + (.value | tostring))' - <<<"$old" 2>/dev/null)" || dump=""
  fi
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    IFS=$'\t' read -r kind a b <<<"$line"
    case "$kind" in
      R | U)
        # Only tools that still exist and are used on this platform.
        tool_exists "$a" && tool_is_used_here "$a" || continue
        if [[ $kind == R ]]; then required+="$a"$'\n'; else used+="$a"$'\n'; fi
        ;;
      G)
        # Not log_file: that's the dotfiles script's own log.
        [[ $a == log_file ]] || settings+="  $a: $b"$'\n'
        ;;
    esac
  done <<<"$dump"
  settings="${settings%$'\n'}"

  local counts
  if [[ -n $from ]]; then
    counts="$(grep -c . <<<"$required" || true) required, $(grep -c . <<<"$used" || true) other tools"
  fi
  if [[ $DRY_RUN == true ]]; then
    if [[ -n $from ]]; then
      log info "dry run, would write $shown/config.yml from $from ($counts)"
    else
      log info "dry run, would write an empty $shown/config.yml (new machine)"
    fi
  else
    mkdir -p "$CONFIG_DIR"
    print_new_config "$settings" >"$DOTYARD_CONFIG"
    if [[ -n $from ]]; then
      write_config_tool_lists "$required" "$used" || return 0
      log success "wrote $shown/config.yml from $from ($counts)"
    else
      log info "new machine: wrote $shown/config.yml (the tools installed here go in it); pick more with: dotyard (or dotyard link <tool>)"
    fi
  fi
  # This run uses the new lists (a dry run has no file to read them from).
  MACHINE_CONFIG_LOADED=true
  REQUIRED_TOOL_NAMES="$required"
  OTHER_TOOL_NAMES="$used"
  while IFS= read -r line; do
    [[ $line =~ ^\ \ ([A-Za-z0-9_]+):\ (.*)$ ]] || continue
    printf -v "SETTING_${BASH_REMATCH[1]}" '=%s' "${BASH_REMATCH[2]}"
  done <<<"$settings"
}
