# Doctor's checks for manifest.yml and config.yml.

# true once check_manifest has read manifest.yml without problems.
MANIFEST_IS_VALID=false

# Prints what is wrong with the YAML of a file. Nothing when it can be read.
#   $1: the file
# Exit code: 1 when it can't be read.
print_yaml_error() {
  # Keeps only the errors: stderr goes to the output, stdout nowhere.
  # shellcheck disable=SC2069
  yq eval '.' "$1" 2>&1 >/dev/null
}

# Checks that manifest.yml is there and can be read.
check_manifest() {
  local yaml_error
  if [[ -z $DOTYARD_REPO ]]; then
    report_failed_check "manifest.yml: DOTYARD_REPO isn't set, and there's no dotfiles repo behind ~/.local/bin/dotfiles or at $(shorten_home_path "$SUGGESTED_REPO_DIR")"
    return 0
  fi
  if [[ ! -f $DOTYARD_TOOLS ]]; then
    report_failed_check "manifest.yml: not found at $DOTYARD_TOOLS"
    return 0
  fi
  if [[ $YQ_OK != true ]]; then
    report_failed_check "manifest.yml: can't check it without mikefarah/yq"
    return 0
  fi
  if ! yaml_error="$(print_yaml_error "$DOTYARD_TOOLS")"; then
    report_failed_check "manifest.yml: invalid YAML: $yaml_error"
    return 0
  fi
  load_manifest
  if [[ $MANIFEST_LOADED != true ]]; then
    report_failed_check "manifest.yml: yq can't read its tools: (is it a map of tools?)"
    return 0
  fi
  MANIFEST_IS_VALID=true
  report_passed_check "manifest.yml: valid YAML, $(grep -c . <<<"$MANIFEST_TOOL_NAMES") tools ($DOTYARD_TOOLS)"
  check_hook_settings
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout; manifest.yml replaced it (#51). Delete it once config.yml is written"
  fi
}

# Shows how many hooks there are, and warns about a hook that dotyard.conf turns
# off but that doesn't exist. Mistakes in that file were shown when it was read.
check_hook_settings() {
  local tool
  while IFS= read -r tool; do
    if [[ -n $tool ]]; then
      log warn "dotyard.conf: [[hooks]] turns off $tool, but dotyard has no general hook for it"
    fi
  done < <(list_turned_off_hooks_without_a_file)
  if [[ $HOOK_SETTINGS_ARE_WRONG == true ]]; then
    report_failed_check "hooks: dotyard.conf has mistakes, so no general hook runs until they are corrected"
  else
    report_passed_check "hooks: $(count_hooks GENERAL) general, $(count_hooks PERSONAL) personal"
  fi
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
    log warn "config.yml: not tools (not in manifest.yml, and no hook has the name): $unknown_tools"
  fi
  if [[ -n $unused_tools ]]; then
    log warn "config.yml: not used on ${PLATFORM:-this platform}, skipped: $unused_tools"
  fi
}
