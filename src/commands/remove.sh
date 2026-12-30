# The remove command: takes a tool out of the dotfiles repo, undoing add.

# remove <tool...>: reverse add without uninstalling the package. The source
# must still be the repo link made by add, so an unrelated config is never
# removed accidentally. The copied config remains in the repo.
cmd_remove() {
  require_manifest
  if [[ $# -eq 0 ]]; then
    log error "remove needs a tool name, e.g. dotyard remove foot"
    exit 2
  fi

  SELECTED_TOOLS=("$@")
  local arg tool src_config repo_config bak target has_tool good="" bad=""
  for arg in "$@"; do
    tool="$(basename "$arg")"
    if [[ ! $tool =~ ^[A-Za-z0-9._-]+$ ]]; then
      log error "$tool: invalid tool name (use letters, numbers, ., _ or -)"
      if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
      continue
    fi

    src_config="$HOME/.config/$tool"
    repo_config="$DOTYARD_REPO/config/$tool"
    bak="$src_config$BACKUP_SUFFIX"

    has_tool="$(query_yaml ".tools.\"$tool\" // \"\"" 2>/dev/null || true)"
    if [[ -z $has_tool || $has_tool == "null" || $has_tool == '""' ]] && [[ $FORCE != true ]]; then
      log error "$tool: no entry exists in manifest.yml"
      if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
      continue
    fi

    target=""
    if [[ -L $src_config ]]; then
      target="$(resolve_symlinks "$src_config")"
      if [[ $target != "$(resolve_symlinks "$repo_config")" && $FORCE != true ]]; then
        log error "$tool: $(shorten_home_path "$src_config") points outside the repo; leaving it alone"
        if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
        continue
      fi
    elif [[ $FORCE != true ]]; then
      log error "$tool: $(shorten_home_path "$src_config") is not a repo symlink; leaving it alone"
      if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
      continue
    fi

    if [[ $target == "$(resolve_symlinks "$repo_config")" ]]; then
      if [[ ! -e $bak && ! -L $bak && $FORCE != true ]]; then
        log error "$tool: no backup at $(shorten_home_path "$bak"); use --force to remove it without restoring the old config"
        if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
        continue
      fi
    fi

    if [[ $DRY_RUN == true ]]; then
      if [[ $target == "$(resolve_symlinks "$repo_config")" ]]; then
        log info "dry run, would unlink $(shorten_home_path "$src_config")"
      elif [[ -L $src_config ]]; then
        log warn "$tool: dry run, would leave the unrelated symlink $(shorten_home_path "$src_config") alone"
      elif [[ -e $src_config ]]; then
        log warn "$tool: dry run, would leave the real config $(shorten_home_path "$src_config") alone"
      fi
      if [[ $target == "$(resolve_symlinks "$repo_config")" ]]; then
        if [[ -e $bak || -L $bak ]]; then
          log info "dry run, would restore $(shorten_home_path "$bak") to $(shorten_home_path "$src_config")"
        else
          log warn "$tool: dry run, no backup exists; --force would leave the config path absent"
        fi
      fi
      log info "dry run, would remove $tool from config.yml and manifest.yml"
      log info "dry run, would remove config/$tool from the repo"
      if [[ -n $good ]]; then good="$good, $tool"; else good="$tool"; fi
      continue
    fi

    if [[ $target == "$(resolve_symlinks "$repo_config")" ]]; then
      run_cmd rm -f "$src_config"
      if [[ -e $bak || -L $bak ]]; then
        if ! run_cmd mv "$bak" "$src_config"; then
          log error "$tool: couldn't restore $(shorten_home_path "$bak"); the repo link was removed"
          if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
          continue
        fi
        log success "$tool: restored $(shorten_home_path "$src_config") from $(shorten_home_path "$bak")"
      else
        log warn "$tool: removed the repo link; no backup was available to restore"
      fi
    elif [[ -e $src_config || -L $src_config ]]; then
      log warn "$tool: --force left the live config alone because it is not the repo link"
    fi

    if [[ -n $has_tool && $has_tool != "null" && $has_tool != '""' ]]; then
      yq eval -i "del(.tools.\"$tool\")" "$DOTYARD_TOOLS"
      log success "$tool: removed from manifest.yml"
    fi
    if ! move_tool_to_config_list "$tool" none; then
      if [[ -n $bad ]]; then bad="$bad, $tool"; else bad="$tool"; fi
      continue
    fi
    run_cmd rm -rf "$repo_config"
    log success "$tool: removed config/$tool from the repo"
    if [[ -n $good ]]; then good="$good, $tool"; else good="$tool"; fi
  done

  print_run_summary removed "$good" "$bad"
  if [[ -n $bad ]]; then
    exit 1
  fi
}
