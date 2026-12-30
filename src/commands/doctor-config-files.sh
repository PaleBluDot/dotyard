# Doctor's checks for the tools' files and config.yml.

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

# Checks that the dotfiles repo, dotyard's own manifests and dotyard.conf are
# there and can be read.
check_manifest() {
  local mistake shown_conf_file
  if [[ -z $DOTYARD_REPO ]]; then
    report_failed_check "dotfiles repo: DOTYARD_REPO isn't set, and there's no dotfiles repo behind ~/.local/bin/dotfiles or at $(shorten_home_path "$SUGGESTED_REPO_DIR")"
    return 0
  fi
  if [[ ! -d $DOTYARD_TOOLS ]]; then
    report_failed_check "dotfiles repo: no config/ folder in $DOTYARD_REPO"
    return 0
  fi
  if [[ $YQ_OK != true ]]; then
    report_failed_check "config.yml: can't read it without mikefarah/yq"
    return 0
  fi
  if ! print_shipped_files_folder >/dev/null 2>&1; then
    report_failed_check "manifests: dotyard's own manifests/ folder isn't there; install dotyard again (see the README)"
    return 0
  fi
  load_manifest
  if [[ $MANIFEST_LOADED != true ]]; then
    while IFS= read -r mistake; do
      report_failed_check "$mistake"
    done < <(list_dotyard_conf_mistakes)
    return 0
  fi
  MANIFEST_IS_VALID=true
  if [[ -f $DOTYARD_CONF_FILE ]]; then
    shown_conf_file="$(shorten_home_path "$DOTYARD_CONF_FILE")"
    report_passed_check "dotyard.conf: no mistakes in the format ($shown_conf_file)"
  fi
  report_passed_check "tools: $(list_manifest_tools | grep -c .) found, $(count_hooks) hooks ($DOTYARD_REPO)"
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout. Delete it once config.yml is written"
  fi
}

# Prints how many hooks the dotfiles repo has.
count_hooks() {
  local hook_path hook_count=0
  for hook_path in "$HOOKS_DIR"/*.sh; do
    if [[ -f $hook_path ]]; then
      hook_count=$((hook_count + 1))
    fi
  done
  echo "$hook_count"
}

# Checks that config.yml is there and can be read, and that its tools exist.
# load_settings has made the file by now, except in a dry run.
check_machine_config() {
  local shown_config yaml_error
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  shown_config="$(shorten_home_path "$DOTYARD_CONFIG")"
  if config_folder_links_into_repo; then
    if [[ $DRY_RUN == true ]]; then
      log info "config.yml: $(shorten_home_path "$CONFIG_DIR") still links into the repo (dry run; doctor without -d makes it a real folder)"
    else
      report_failed_check "config.yml: $(shorten_home_path "$CONFIG_DIR") links into the repo; it must be a real folder"
    fi
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    if [[ $DRY_RUN == true ]]; then
      log info "config.yml: not there yet (dry run; doctor without -d writes it)"
    else
      report_failed_check "config.yml: not found at $shown_config"
    fi
    return 0
  fi
  if ! yaml_error="$(print_yaml_error "$DOTYARD_CONFIG")"; then
    report_failed_check "config.yml: invalid YAML: $yaml_error"
    return 0
  fi
  if ! config_lists_are_lists; then
    report_failed_check "config.yml: required: and tools: must be lists (required: [git, zsh])"
    return 0
  fi
  warn_about_tools_in_config
  report_passed_check "config.yml: $(grep -c . <<<"$REQUIRED_TOOL_NAMES" || true) required, $(grep -c . <<<"$OTHER_TOOL_NAMES" || true) other tools ($shown_config)"
}

# Says whether the folder of config.yml is a link to the dotfiles repo. This
# machine's settings would then end up in the repo.
config_folder_links_into_repo() {
  [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]
}

# Says whether required: and tools: in config.yml are lists. Leaving one out is
# fine.
config_lists_are_lists() {
  local wrong_values
  # !!seq is YAML's name for a list. This prints what isn't one.
  wrong_values="$(yq eval '(.required // [] | select(tag != "!!seq")), (.tools // [] | select(tag != "!!seq"))' "$DOTYARD_CONFIG" 2>/dev/null)" || true
  [[ -z $wrong_values ]]
}

# Warns about names in config.yml that aren't tools, or that aren't used here.
warn_about_tools_in_config() {
  local tool unknown_tools="" unused_tools=""
  while IFS= read -r tool; do
    if [[ -z $tool ]]; then
      continue
    fi
    if ! tool_exists "$tool"; then
      unknown_tools="${unknown_tools:+$unknown_tools }$tool"
    elif ! tool_is_used_here "$tool"; then
      unused_tools="${unused_tools:+$unused_tools }$tool"
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ -n $unknown_tools ]]; then
    log warn "config.yml: not tools (not in the repo's config/, in dotyard.conf or in hooks/): $unknown_tools"
  fi
  if [[ -n $unused_tools ]]; then
    log warn "config.yml: not used on ${PLATFORM:-this platform}, skipped: $unused_tools"
  fi
}
