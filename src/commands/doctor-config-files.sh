# Doctor's checks for manifest.yml and dotyard.conf.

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
  if ! dotfiles_repo_is_there; then
    # report_config_mistakes has shown it when the repo setting is wrong. With
    # another mistake, that can be in the line that says where the repo is.
    if [[ -n $REPO_FROM_ENVIRONMENT || -z $DOTYARD_REPO$MACHINE_CONFIG_MISTAKES ]]; then
      report_failed_check "$(print_missing_repo_message)"
    fi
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
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout; manifest.yml replaced it (#51). Delete it once dotyard.conf is written"
  fi
}

# Checks that dotyard.conf is there, and that its tools exist. load_settings has made the file by now, except in a dry run.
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
  # When yq was missing at the start, this couldn't be checked then.
  report_unknown_tools_in_config
  # report_config_mistakes has shown them.
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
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
  warn_about_unused_tools_in_config
  report_passed_check "dotyard.conf: $(grep -c . <<<"$REQUIRED_TOOL_NAMES" || true) required, $(grep -c . <<<"$OTHER_TOOL_NAMES" || true) other tools ($shown_config)"
}

# Says whether the folder of dotyard.conf is a link to the dotfiles repo. This
# machine's settings would then end up in the repo.
config_folder_links_into_repo() {
  [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]
}

# Shows every mistake in dotyard.conf as a failed check, also a repo setting that
# doesn't lead to a dotfiles repo. This comes before the other checks, because a
# mistake can make those fail too.
report_config_mistakes() {
  local mistake
  while IFS= read -r mistake; do
    if [[ -n $mistake ]]; then
      report_failed_check "$mistake"
    fi
  done <<<"$MACHINE_CONFIG_MISTAKES"$'\n'"$(print_repo_setting_mistake)"
}

# Prints the lines of dotyard.conf without a mistake, as read_conf_file does.
print_good_config_lines() {
  if [[ -f $DOTYARD_CONFIG ]]; then
    read_conf_file "$DOTYARD_CONFIG" settings 2>/dev/null || true
  fi
}

# Prints what is wrong with the folder in the repo setting, in the form of
# print_config_mistakes. Nothing when it is a dotfiles repo or isn't set.
print_repo_setting_mistake() {
  local line_number section key value
  while IFS="$CONF_SEPARATOR" read -r line_number _ section _ key value; do
    if [[ $section != settings || $key != repo ]]; then
      continue
    fi
    set_full_folder_path "$value"
    if ! folder_is_dotfiles_repo "$FULL_PATH"; then
      print_config_line_mistake "$line_number" \
        "$(print_repo_folder_problem "$FULL_PATH"); correct it with: dotyard init --path <folder>"
    fi
  done < <(print_good_config_lines)
}

# true once report_unknown_tools_in_config has looked at the tools.
TOOLS_IN_CONFIG_CHECKED=false

# Shows every tool in dotyard.conf that dotyard doesn't know as a failed check, once
# in a run. Does nothing while the list of all tools can't be read.
report_unknown_tools_in_config() {
  local line_number tool section key
  if [[ $TOOLS_IN_CONFIG_CHECKED == true || $MANIFEST_LOADED != true ]]; then
    return 0
  fi
  TOOLS_IN_CONFIG_CHECKED=true
  while IFS="$CONF_SEPARATOR" read -r line_number tool section _ key _; do
    if is_name_list "$section"; then
      tool="$key"
    elif [[ -n $key ]]; then
      # A line in a section such as [[fd.package]]. The section's own line has
      # the tool too, and once is enough.
      continue
    fi
    if [[ -n $tool ]] && ! tool_exists "$tool"; then
      report_failed_check "$(print_config_line_mistake "$line_number" \
        "dotyard doesn't know the tool $tool (dotyard list tools shows the ones it knows)")"
    fi
  done < <(print_good_config_lines)
}

# Warns about tools in dotyard.conf that aren't used on this platform.
warn_about_unused_tools_in_config() {
  local tool unused_tools=""
  while IFS= read -r tool; do
    if [[ -n $tool ]] && tool_exists "$tool" && ! tool_is_used_here "$tool"; then
      unused_tools="${unused_tools:+$unused_tools }$tool"
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ -n $unused_tools ]]; then
    log warn "dotyard.conf: not used on ${PLATFORM:-this platform}, skipped: $unused_tools"
  fi
}
