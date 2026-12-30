# Copies config files to places outside the home folder, such as /etc.
#
# These are copies owned by root instead of links. A file that was in the way
# is backed up and put back by unlink. A copied systemd unit is turned on.

# Where a system file that was in the way is kept, so unlink can put it
# back. Not next to it: a .bak in a hooks folder would still be run.
SYSTEM_BACKUP_DIR="/var/lib/dotyard/backup"

# For a copied systemd unit: reload systemd when the file was just copied
# ($4 = copied), and enable the unit when it has [Install] and isn't
# enabled yet. Containers have no running systemd: warn, don't fail.
turn_on_systemd_unit() {
  local tool="$1" src="$2" dest_path="$3" copied="${4:-false}" unit
  case "$dest_path" in
    /etc/systemd/*) ;;
    *) return 0 ;;
  esac
  if ! command -v systemctl >/dev/null 2>&1; then
    return 0
  fi
  unit="$(basename "$dest_path")"
  if [[ $copied == true ]] && ! run_cmd_as_root systemctl daemon-reload; then
    log warn "$tool: systemctl daemon-reload failed (no running systemd?)"
    return 0
  fi
  if [[ $(tool_link_enable "$src" "$dest_path") == true ]] && ! systemctl is-enabled --quiet "$unit" 2>/dev/null; then
    if run_cmd_as_root systemctl enable --now "$unit"; then
      log success "$tool: enabled $unit"
    else
      log warn "$tool: couldn't enable $unit"
    fi
  fi
}

# Put a root-owned copy of a system file in place (a dest outside $HOME). Asks
# before replacing a different file; the old one goes to
# $SYSTEM_BACKUP_DIR. Returns 1 when the copy isn't in place afterwards.
install_system_file() {
  local tool="$1" src="$2" dest_path="$3"
  local src_path state mode tmp
  src_path="$(config_source_path "$src")"
  if [[ ! -f $src_path ]]; then
    log error "$tool: source config/$src doesn't exist"
    return 1
  fi
  state="$(print_system_file_state "$src_path" "$dest_path")"
  log debug "$tool: $dest_path is $state"

  case "$state" in
    copied)
      log success "$tool: already in place: $dest_path (root-owned copy)"
      turn_on_systemd_unit "$tool" "$src" "$dest_path"
      return 0
      ;;
    folder)
      log warn "$tool: $dest_path is a folder; left it alone"
      return 1
      ;;
    differs)
      if [[ $FORCE != true ]]; then
        if [[ $DRY_RUN == true ]]; then
          log info "dry run, would ask: $dest_path differs from the repo. Replace it?"
        elif ! ask_yes_or_no "$tool: $dest_path differs from the repo. Replace it (the old one is kept in $SYSTEM_BACKUP_DIR)?"; then
          log warn "$tool: left $dest_path alone"
          return 1
        fi
      fi
      if [[ ! -e $SYSTEM_BACKUP_DIR$dest_path ]]; then
        run_cmd_as_root mkdir -p "$(dirname "$SYSTEM_BACKUP_DIR$dest_path")"
        run_cmd_as_root cp -P "$dest_path" "$SYSTEM_BACKUP_DIR$dest_path"
      fi
      ;;
  esac

  SOMETHING_CHANGED=true
  mode=644
  if [[ -x $src_path ]]; then
    mode=755
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would copy config/$src to $dest_path (root-owned, $mode)"
    turn_on_systemd_unit "$tool" "$src" "$dest_path" true
    return 0
  fi
  tmp="$(mktemp)"
  print_filled_system_file "$src_path" >"$tmp"
  run_cmd_as_root mkdir -p "$(dirname "$dest_path")"
  if [[ -L $dest_path ]]; then
    run_cmd_as_root rm -f "$dest_path"
  fi
  if ! run_cmd_as_root install -o 0 -g 0 -m "$mode" "$tmp" "$dest_path"; then
    rm -f "$tmp"
    log error "$tool: copying $dest_path failed"
    return 1
  fi
  rm -f "$tmp"
  log success "$tool: copied $dest_path (root-owned, $mode)"
  turn_on_systemd_unit "$tool" "$src" "$dest_path" true
}

# Remove a system file that is still the repo's copy, and put back what
# was there before. A changed file is left alone.
remove_system_file() {
  local tool="$1" src="$2" dest_path="$3" state unit
  state="$(print_system_file_state "$(config_source_path "$src")" "$dest_path")"
  case "$state" in
    missing)
      log info "$tool: $dest_path isn't there; nothing to do"
      return 0
      ;;
    copied) ;;
    *)
      log warn "$tool: $dest_path differs from the repo ($(describe_link_state "$state")); left it alone"
      return 0
      ;;
  esac
  unit="$(basename "$dest_path")"
  if [[ $(tool_link_enable "$src" "$dest_path") == true ]] &&
    command -v systemctl >/dev/null 2>&1; then
    run_cmd_as_root systemctl disable --now "$unit" || log warn "$tool: couldn't disable $unit"
  fi
  run_cmd_as_root rm "$dest_path"
  if [[ -e $SYSTEM_BACKUP_DIR$dest_path || -L $SYSTEM_BACKUP_DIR$dest_path ]]; then
    run_cmd_as_root mv "$SYSTEM_BACKUP_DIR$dest_path" "$dest_path"
    if [[ $DRY_RUN != true ]]; then
      log success "$tool: removed $dest_path and put the old one back"
    fi
  elif [[ $DRY_RUN != true ]]; then
    log success "$tool: removed $dest_path"
  fi
  if [[ $dest_path == /etc/systemd/* ]] && command -v systemctl >/dev/null 2>&1; then
    run_cmd_as_root systemctl daemon-reload || true
  fi
}
