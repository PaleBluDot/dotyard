# Doctor's checks for the manifests and dotyard.conf.

# true once check_manifest has read the tools without problems.
MANIFEST_IS_VALID=false

# Prints what is wrong with the YAML of a file. Nothing when it can be read.
#   $1: the file
# Exit code: 1 when it can't be read.
print_yaml_error() {
  # Keeps only the errors: stderr goes to the output, stdout nowhere.
  # shellcheck disable=SC2069
  yq eval '.' "$1" 2>&1 >/dev/null
}

# Checks that the dotfiles repo and dotyard's own manifests are there and can be
# read. check_machine_config checks dotyard.conf.
check_manifest() {
  local mistake
  if [[ -z $DOTYARD_REPO ]]; then
    report_failed_check "dotfiles repo: DOTYARD_REPO isn't set, and there's no dotfiles repo behind ~/.local/bin/dotfiles or at $(shorten_home_path "$SUGGESTED_REPO_DIR")"
    return 0
  fi
  if [[ ! -d $DOTYARD_TOOLS ]]; then
    report_failed_check "dotfiles repo: no config/ folder in $DOTYARD_REPO"
    return 0
  fi
  if [[ $YQ_OK != true ]]; then
    report_failed_check "tools: can't check them without mikefarah/yq"
    return 0
  fi
  if ! print_shipped_files_folder >/dev/null 2>&1; then
    report_failed_check "manifests: dotyard's own manifests/ folder isn't there; install dotyard again (see the README)"
    return 0
  fi
  load_manifest
  if [[ $MANIFEST_LOADED != true ]]; then
    while IFS= read -r mistake; do
      if [[ -n $mistake ]]; then
        report_failed_check "$mistake"
      fi
    done <<<"$SHIPPED_MANIFEST_MISTAKES"
    report_failed_check "manifests: dotyard's own manifests have mistakes in them; install dotyard again (see the README)"
    return 0
  fi
  MANIFEST_IS_VALID=true
  report_passed_check "tools: $(list_manifest_tools | grep -c .) found ($DOTYARD_REPO)"
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout. Delete it once dotyard.conf is written"
  fi
}

# Checks that dotyard.conf is there and can be read, and that its tools exist.
# load_settings has made the file by now, except in a dry run.
check_machine_config() {
  local shown_config
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  shown_config="$(shorten_home_path "$DOTYARD_CONFIG")"
  if config_folder_links_into_repo; then
    if [[ $DRY_RUN == true ]]; then
      log info "dotyard.conf: $(shorten_home_path "$CONFIG_DIR") still links into the repo (dry run; doctor without -d makes it a real folder)"
    else
      report_failed_check "dotyard.conf: $(shorten_home_path "$CONFIG_DIR") links into the repo; it must be a real folder"
    fi
    return 0
  fi
  # Before the check below: a broken link or a folder is a mistake too.
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    report_config_mistakes
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    if [[ $DRY_RUN == true ]]; then
      log info "dotyard.conf: not there yet (dry run; doctor without -d writes it)"
    else
      report_failed_check "dotyard.conf: not found at $shown_config"
    fi
    return 0
  fi
  warn_about_tools_in_config
  report_passed_check "dotyard.conf: $(grep -c . <<<"$REQUIRED_TOOL_NAMES" || true) required, $(grep -c . <<<"$OTHER_TOOL_NAMES" || true) other tools ($shown_config)"
}

# Says whether the folder of dotyard.conf is a link to the dotfiles repo. This
# machine's settings would then end up in the repo.
config_folder_links_into_repo() {
  [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]
}

# Shows every mistake in dotyard.conf as a failed check. Nothing without mistakes.
report_config_mistakes() {
  local mistake
  while IFS= read -r mistake; do
    if [[ -n $mistake ]]; then
      report_failed_check "$mistake"
    fi
  done <<<"$MACHINE_CONFIG_MISTAKES"
}

# Warns about names in dotyard.conf that are archived, that aren't tools, or that
# aren't used here.
warn_about_tools_in_config() {
  local tool archived_tools="" unknown_tools="" unused_tools=""
  while IFS= read -r tool; do
    if [[ -z $tool ]]; then
      continue
    fi
    if tool_is_archived "$tool"; then
      archived_tools="${archived_tools:+$archived_tools }$tool"
    elif ! tool_exists "$tool"; then
      unknown_tools="${unknown_tools:+$unknown_tools }$tool"
    elif ! tool_is_used_here "$tool"; then
      unused_tools="${unused_tools:+$unused_tools }$tool"
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ -n $archived_tools ]]; then
    log warn "dotyard.conf: archived in your dotfiles repo, skipped: $archived_tools. Remove what is left of their links with: dotyard unlink $archived_tools. Or move them from archive/ back to config/"
  fi
  if [[ -n $unknown_tools ]]; then
    log warn "dotyard.conf: not tools (not a name that a tool can have): $unknown_tools"
  fi
  if [[ -n $unused_tools ]]; then
    log warn "dotyard.conf: not used on ${PLATFORM:-this platform}, skipped: $unused_tools"
  fi
}
