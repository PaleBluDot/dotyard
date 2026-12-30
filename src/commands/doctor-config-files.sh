# Doctor's checks for the manifests and dotyard.conf. A mistake in dotyard.conf is only
# shown, never corrected: only the user knows what the line had to say.

# true once check_manifest has read the tools without problems.
MANIFEST_IS_VALID=false

# true when dotyard knows no dotfiles repo at all. Set by check_manifest.
REPO_IS_UNKNOWN=false

# true when dotyard.conf has a mistake in it, or names a repo that isn't there. It isn't
# sure then what belongs on this machine, so no tool is repaired. Set by
# check_config_mistakes.
CONFIG_HAS_MISTAKES=false

# Checks that the dotfiles repo and dotyard's own manifests are there and can be
# read, and reads the settings. check_machine_config checks dotyard.conf.
check_manifest() {
  local mistake
  if ! dotfiles_repo_is_there; then
    # check_config_mistakes has shown it when the repo setting is wrong. With
    # another mistake, that can be in the line that says where the repo is.
    if [[ -n $REPO_FROM_ENVIRONMENT || -z $DOTYARD_REPO$MACHINE_CONFIG_MISTAKES ]]; then
      report_failed_check "$(print_missing_repo_message)"
      if [[ -z $DOTYARD_REPO ]]; then
        REPO_IS_UNKNOWN=true
        # doctor fix shows them in its list, see show_problems_for_user.
        if [[ $DOCTOR_FIXES_PROBLEMS != true ]]; then
          print_ways_to_get_repo >&2
        fi
      fi
    fi
    return 0
  fi
  if ! print_shipped_files_folder >/dev/null 2>&1; then
    report_failed_check "manifests: dotyard's own manifests/ folder isn't there; install dotyard again (see the README)"
    return 0
  fi
  # Not only load_manifest: an old config can name tools that aren't in the repo, and
  # the manifests of those can have mistakes in them too.
  load_settings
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
}

# Checks that dotyard.conf is in a folder of its own, and shows what is in it.
check_machine_config() {
  local shown_config
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  shown_config="$(shorten_home_path "$DOTYARD_CONFIG")"
  if config_folder_links_into_repo; then
    report_failed_check "dotyard.conf: $(shorten_home_path "$CONFIG_DIR") links into the repo, and it must be a real folder; remove the link with: rm $(shorten_home_path "$CONFIG_DIR"), then run: dotyard setup"
    return 0
  fi
  # check_config_mistakes has shown them.
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    # Normal on a new machine.
    log info "dotyard.conf: not there yet ($shown_config); dotyard setup makes it"
    return 0
  fi
  warn_about_archived_tools_in_config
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
check_config_mistakes() {
  local mistake
  while IFS= read -r mistake; do
    if [[ -n $mistake ]]; then
      CONFIG_HAS_MISTAKES=true
      report_failed_check "$mistake"
    fi
  done <<<"$MACHINE_CONFIG_MISTAKES"$'\n'"$(print_repo_setting_mistake)"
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
  done <<<"$MACHINE_CONFIG_LINES"
}

# Checks for a theme line from an older dotyard, which does nothing. With a mistake in
# the file, that comes first: the file can't be written until it is right.
check_old_theme_setting() {
  local line_number section key
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  while IFS="$CONF_SEPARATOR" read -r line_number _ section _ key _; do
    if [[ $section == settings && $key == theme ]]; then
      report_repairable_problem \
        "$(print_config_line_mistake "$line_number" "dotyard doesn't do themes any more, so this line can go")" \
        "take the theme line, which does nothing, out of dotyard.conf" repair_old_theme_setting
    fi
  done <<<"$MACHINE_CONFIG_LINES"
}

# Takes the theme line out of dotyard.conf. Every other line stays as it is.
# Exit code: 1 when the file can't be written.
repair_old_theme_setting() {
  replace_conf_file "$DOTYARD_CONFIG" print_config_without_theme || return 1
  log success "dotyard.conf: took out the theme line"
  read_machine_config_again
}

# Prints dotyard.conf without the theme line in [[settings]].
# Exit code: 1 when the file can't be read or printing fails.
print_config_without_theme() {
  local line current_section=""
  while IFS= read -r line || [[ -n $line ]]; do
    split_conf_line "$line"
    if [[ $LINE_KIND == section ]]; then
      current_section="$LINE_SECTION"
    elif [[ $LINE_KIND == value && $current_section == settings && $LINE_KEY == theme ]]; then
      continue
    fi
    printf '%s\n' "$line" || return 1
  done <"$DOTYARD_CONFIG" || return 1
}

# Shows every name in dotyard.conf that no tool can have as a failed check. Any
# other name is fine: without a manifest, a tool gets the package with its name.
check_tool_names_in_config() {
  local line_number tool section key
  while IFS="$CONF_SEPARATOR" read -r line_number tool section _ key _; do
    if is_name_list "$section"; then
      tool="$key"
    elif [[ -n $key ]]; then
      # A line in a section such as [[fd.package]]. The section's own line has
      # the tool too, and once is enough.
      continue
    fi
    if [[ -n $tool ]] && ! name_can_be_a_tool "$tool"; then
      report_failed_check "$(print_config_line_mistake "$line_number" \
        "no tool can have the name $tool (use letters, numbers, ., _ and -, and not one of: $FOLDERS_THAT_ARE_NOT_TOOLS)")"
    fi
  done <<<"$MACHINE_CONFIG_LINES"
}

# Says whether dotyard.conf has a section for a tool, such as [[fd.package]].
#   $1: the tool
tool_has_section_in_config() {
  local tool
  while IFS="$CONF_SEPARATOR" read -r _ tool _; do
    if [[ $tool == "$1" ]]; then
      return 0
    fi
  done <<<"$MACHINE_CONFIG_LINES"
  return 1
}

# Says whether anything but its name in a list of dotyard.conf tells dotyard about a
# tool: a manifest, a config in the repo or its archive, a section, a hook, or that it
# is installed.
#   $1: the tool
tool_is_known() {
  set_tool_hook "$1"
  [[ -f $SHIPPED_MANIFESTS_FOLDER/$1.conf || -e $DOTYARD_TOOLS/$1 || -n $HOOK_PATH ]] ||
    tool_is_archived "$1" || tool_has_section_in_config "$1" || tool_is_installed "$1"
}

# Warns about the names in [[required]] and [[tools]] that can be typing mistakes.
# It isn't an error: a tool can have only a package with its name.
check_unknown_tools_in_config() {
  local line_number section tool
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  while IFS="$CONF_SEPARATOR" read -r line_number _ section _ tool _; do
    # check_tool_names_in_config has shown the names that no tool can have.
    if is_name_list "$section" && [[ -n $tool ]] && name_can_be_a_tool "$tool" && ! tool_is_known "$tool"; then
      log warn "$(print_config_line_mistake "$line_number" \
        "dotyard doesn't know this tool, so link installs the package with that name. Is it a typing mistake?")"
    fi
  done <<<"$MACHINE_CONFIG_LINES"
}

# Warns about tools in dotyard.conf that are archived, and names the command that
# removes what is left of them here.
warn_about_archived_tools_in_config() {
  local tool archived_tools=""
  while IFS= read -r tool; do
    if [[ -n $tool ]] && tool_is_archived "$tool"; then
      archived_tools="${archived_tools:+$archived_tools }$tool"
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ -n $archived_tools ]]; then
    log warn "dotyard.conf: archived in your dotfiles repo, skipped: $archived_tools. Remove what is left of their links with: dotyard unlink $archived_tools. Or move them from archive/ back to config/"
  fi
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
