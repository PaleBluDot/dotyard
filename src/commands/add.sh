# The add command: copies a config from ~/.config into the dotfiles repo.
#
# It also works out which package installed the tool, adds the tool to
# manifest.yml, and links the config back into place.

# Detect the package name that installed $tool on the current OS, if any.
find_package_of_tool() {
  local tool="$1" cmd pkg="" lower real_cmd out
  cmd="$(command -v "$tool" 2>/dev/null || true)"
  if [[ -z $cmd ]]; then
    lower="$(echo "$tool" | tr '[:upper:]' '[:lower:]')"
    cmd="$(command -v "$lower" 2>/dev/null || true)"
  fi
  if [[ -n $cmd ]]; then
    real_cmd="$(readlink -f "$cmd" 2>/dev/null || echo "$cmd")"
  fi

  case "$PKG_MANAGER" in
    pacman)
      if [[ -n ${real_cmd:-} ]]; then
        out="$(pacman -Qo "$real_cmd" 2>/dev/null || pacman -Qo "$cmd" 2>/dev/null || true)"
        if [[ -n $out ]]; then
          pkg="$(awk '{for(i=1;i<=NF;i++) if($i=="by") {print $(i+1); exit}}' <<<"$out")"
        fi
      fi
      if [[ -z $pkg ]]; then
        pkg="$(pacman -Q "$tool" 2>/dev/null | awk '{print $1}' || true)"
      fi
      if [[ -n $pkg ]] && pacman -Qm "$pkg" >/dev/null 2>&1; then
        pkg="aur/$pkg"
      fi
      ;;
    apt)
      if [[ -n ${real_cmd:-} ]]; then
        out="$(dpkg -S "$real_cmd" 2>/dev/null || dpkg -S "$cmd" 2>/dev/null || true)"
        if [[ -n $out ]]; then
          pkg="${out%%:*}"
        fi
      fi
      if [[ -z $pkg ]]; then
        pkg="$(dpkg -l "$tool" 2>/dev/null | awk '/^ii/ {print $2; exit}' || true)"
      fi
      ;;
    dnf)
      if [[ -n ${real_cmd:-} ]]; then
        pkg="$(rpm -q --qf '%{NAME}' -f "$real_cmd" 2>/dev/null || rpm -q --qf '%{NAME}' -f "$cmd" 2>/dev/null || true)"
      fi
      if [[ -z $pkg || $pkg == *"is not owned"* ]]; then
        pkg="$(rpm -q --qf '%{NAME}' "$tool" 2>/dev/null || true)"
      fi
      if [[ $pkg == *"is not owned"* ]]; then
        pkg=""
      fi
      ;;
    brew)
      if command -v brew >/dev/null 2>&1; then
        pkg="$(brew list --formula -1 2>/dev/null | grep -x "$tool" || brew list --cask -1 2>/dev/null | grep -x "$tool" || true)"
      fi
      ;;
    winget)
      if command -v winget >/dev/null 2>&1; then
        pkg="$(winget list -e --name "$tool" 2>/dev/null | awk 'NR>2 {print $2; exit}' || true)"
      fi
      ;;
  esac
  echo "$pkg"
}

# add <tool...>: adopt an existing ~/.config/<tool> into the repo:
# copies it into config/<tool>, adds an entry in manifest.yml with detected
# package on this machine and link to ~/.config/<tool>, backs up the original,
# and links it into place (also adding it to config.yml tools:).
cmd_add() {
  require_manifest
  if [[ $# -eq 0 ]]; then
    log error "add needs a tool name, e.g. dotyard add starship"
    exit 2
  fi

  SELECTED_TOOLS=("$@")
  local arg tool src_config src_copy repo_config pkg good="" bad="" has_tool target bak yq_entry
  for arg in "$@"; do
    tool="${arg%/}"
    tool="${tool##*/}"
    if [[ ! $tool =~ ^[A-Za-z0-9._-]+$ ]]; then
      log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
      bad="${bad:+$bad, }$tool"
      continue
    fi
    src_config="$HOME/.config/$tool"
    repo_config="$DOTYARD_REPO/config/$tool"

    if [[ ! -e $src_config && ! -L $src_config ]]; then
      log error "$tool: $(shorten_home_path "$src_config") does not exist"
      bad="${bad:+$bad, }$tool"
      continue
    fi

    if [[ -L $src_config ]]; then
      target="$(resolve_symlinks "$src_config")"
      if [[ $target == "$(resolve_symlinks "$repo_config")" ]]; then
        log warn "$tool: $(shorten_home_path "$src_config") is already linked to the repo"
        continue
      fi
    fi

    if [[ -e $repo_config || -L $repo_config ]]; then
      if [[ $FORCE != true ]]; then
        log error "$tool: config/$tool already exists in the repo; use --force to overwrite"
        bad="${bad:+$bad, }$tool"
        continue
      fi
      log warn "$tool: --force: overwriting existing config/$tool in the repo"
      if [[ $DRY_RUN != true ]]; then
        run_cmd rm -rf "$repo_config"
      fi
    fi

    has_tool="$(query_yaml ".tools.\"$tool\" // \"\"" 2>/dev/null || true)"
    if [[ -n $has_tool && $has_tool != "null" && $has_tool != '""' ]]; then
      if [[ $FORCE != true ]]; then
        log error "$tool: already exists in manifest.yml; use --force to overwrite"
        bad="${bad:+$bad, }$tool"
        continue
      fi
      log warn "$tool: --force: updating entry in manifest.yml"
    fi

    pkg="$(find_package_of_tool "$tool")"
    if [[ -n $pkg ]]; then
      log info "$tool: detected package on ${PLATFORM:-this platform}: $pkg"
    else
      log debug "$tool: no package detected on ${PLATFORM:-this platform}"
    fi

    # 1. Copy ~/.config/<tool> into config/<tool> in repo
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, would copy $(shorten_home_path "$src_config") -> config/$tool"
    else
      run_cmd mkdir -p "$DOTYARD_REPO/config"
      src_copy="$src_config"
      # Copy the target's contents when ~/.config/<tool> is an existing
      # symlink. The symlink itself is moved to the backup below.
      if [[ -L $src_copy ]]; then
        src_copy="$(resolve_symlinks "$src_copy")"
      fi
      if [[ -d $src_config ]]; then
        run_cmd cp -R "$src_copy" "$repo_config"
      else
        run_cmd cp "$src_copy" "$repo_config"
      fi
      if [[ -d "$repo_config/.git" ]]; then
        run_cmd rm -rf "$repo_config/.git"
        log warn "$tool: removed .git from repo copy (nested repos not supported)"
      fi
      log success "$tool: copied $(shorten_home_path "$src_config") -> config/$tool"
    fi

    # 2. Add entry to manifest.yml
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, would add $tool to manifest.yml (package.${PLATFORM:-all}: ${pkg:-<none>}, links: $tool: \$HOME/.config/$tool)"
    else
      # Assign the complete entry so --force cannot leave stale package,
      # command, links or clone fields from an older definition behind.
      if [[ -n $pkg && -n ${PLATFORM:-} ]]; then
        yq_entry=".tools.\"$tool\" = {\"package\": {\"$PLATFORM\": \"$pkg\"}, \"links\": {\"$tool\": \"\$HOME/.config/$tool\"}}"
      else
        yq_entry=".tools.\"$tool\" = {\"links\": {\"$tool\": \"\$HOME/.config/$tool\"}}"
      fi
      yq eval -i "$yq_entry" "$DOTYARD_TOOLS"
      yq eval -i '.tools |= sort_keys(.)' "$DOTYARD_TOOLS"
      log success "$tool: added to manifest.yml"
    fi

    # 3. Back up ~/.config/<tool> so linking won't conflict with a real folder
    if [[ $DRY_RUN == true ]]; then
      log info "dry run, would replace $(shorten_home_path "$src_config") with symlink -> config/$tool"
    else
      if [[ $FORCE == true ]]; then
        run_cmd rm -rf "$src_config"
      else
        bak="$src_config$BACKUP_SUFFIX"
        if [[ -e $bak || -L $bak ]]; then
          run_cmd rm -rf "$bak"
        fi
        run_cmd mv "$src_config" "$bak"
        log warn "$tool: backed up $(shorten_home_path "$src_config") to $(shorten_home_path "$bak")"
      fi
    fi

    # 4. Reload manifest.yml cache and link the tool
    if [[ $DRY_RUN != true ]]; then
      MANIFEST_LOADED=false
      MANIFEST_TOOL_NAMES=""
      load_manifest
      SOMETHING_CHANGED=false
      if ! set_up_tool "$tool" tools; then
        bad="${bad:+$bad, }$tool"
      else
        good="${good:+$good, }$tool"
      fi
    else
      good="${good:+$good, }$tool"
    fi
  done

  render_theme_if_changed
  print_run_summary "added and linked" "$good" "$bad"
  if [[ -n $bad ]]; then
    exit 1
  fi
}
