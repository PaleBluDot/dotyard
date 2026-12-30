# The doctor command: checks what dotyard needs and fixes what it can.
#
# Each check prints one line. Failed checks are counted in FAILED_CHECKS, which
# decides the exit code.

FAILED_CHECKS=0
YQ_OK=false

report_passed_check()   { log success "$1"; }
# $((x + 1)) instead of ((x++)): ((x++)) returns 1 when x was 0, and
# set -e would end the script right there.
report_failed_check() { log error "$1"; FAILED_CHECKS=$((FAILED_CHECKS + 1)); }

check_operating_system() {
  case "$DOTYARD_OS" in
    "")
      report_failed_check "OS: not supported ($(uname -s))"
      ;;
    linux)
      if [[ -n $DISTRO_FAMILY ]]; then
        report_passed_check "OS: linux, $DOTYARD_DISTRO (package manager: $PKG_MANAGER)"
      else
        report_failed_check "OS: linux, but this distro isn't supported ($DOTYARD_DISTRO)"
      fi
      ;;
    *)
      report_passed_check "OS: $DOTYARD_OS"
      ;;
  esac
}

# Why a prerequisite is still missing after install_prerequisite.
explain_missing_program() {
  if [[ $DRY_RUN == true ]]; then
    echo "not installed (dry run: nothing was installed)"
  else
    echo "not installed"
  fi
}

check_git() {
  if ! command -v git >/dev/null 2>&1; then
    install_prerequisite git || true
    if ! command -v git >/dev/null 2>&1; then
      report_failed_check "git: $(explain_missing_program)"
      return 0
    fi
  fi
  report_passed_check "git: $(git --version) at $(command -v git)"
}

# Two different tools are called yq. The plan needs mikefarah/yq (Go, v4);
# the Python one (kislyuk/yq) has a different syntax.
check_yq() {
  if ! command -v yq >/dev/null 2>&1; then
    install_prerequisite yq || true
    if ! command -v yq >/dev/null 2>&1; then
      report_failed_check "yq: $(explain_missing_program) (needs mikefarah/yq v4)"
      return 0
    fi
  fi

  local version
  version="$(yq --version 2>&1 || true)"
  log debug "yq --version: $version"

  case "$version" in
    *mikefarah*)
      YQ_OK=true
      report_passed_check "yq: $version at $(command -v yq)"
      ;;
    *)
      # Not replaced automatically: both install a command called yq.
      report_failed_check "yq: $(command -v yq) is not mikefarah/yq ($version); remove it, then run doctor again"
      ;;
  esac
}

MANIFEST_IS_VALID=false

# manifest.yml: there, valid YAML, read.
check_manifest() {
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
  # 2>&1 >/dev/null: keep only the error text, throw the parsed output away.
  local err
  if ! err="$(yq eval '.' "$DOTYARD_TOOLS" 2>&1 >/dev/null)"; then
    report_failed_check "manifest.yml: invalid YAML: $err"
    return 0
  fi
  load_manifest
  if [[ $MANIFEST_LOADED != true ]]; then
    report_failed_check "manifest.yml: yq can't read its tools: (is it a map of tools?)"
    return 0
  fi
  MANIFEST_IS_VALID=true
  local hooks=0 hook
  for hook in "$HOOKS_DIR"/*.sh; do
    [[ -f $hook ]] && hooks=$((hooks + 1))
  done
  report_passed_check "manifest.yml: valid YAML, $(grep -c . <<<"$MANIFEST_TOOL_NAMES") tools, $hooks hooks ($DOTYARD_TOOLS)"
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout; manifest.yml replaced it (#51). Delete it once config.yml is written"
  fi
}

# config.yml: this machine's file (written by load_settings when it was
# missing), valid, and only names of tools used here.
check_machine_config() {
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  local shown
  shown="$(shorten_home_path "$DOTYARD_CONFIG")"
  if [[ -L $CONFIG_DIR && $(resolve_symlinks "$CONFIG_DIR") == "$(resolve_symlinks "$DOTYARD_REPO/config/dotfiles")" ]]; then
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
      report_failed_check "config.yml: not found at $shown"
    fi
    return 0
  fi
  local err
  if ! err="$(yq eval '.' "$DOTYARD_CONFIG" 2>&1 >/dev/null)"; then
    report_failed_check "config.yml: invalid YAML: $err"
    return 0
  fi
  if [[ -n $(yq eval '(.required // [] | select(tag != "!!seq")), (.tools // [] | select(tag != "!!seq"))' "$DOTYARD_CONFIG" 2>/dev/null) ]]; then
    report_failed_check "config.yml: required: and tools: must be lists (required: [git, zsh])"
    return 0
  fi
  local name unknown="" elsewhere=""
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    if ! tool_exists "$name"; then
      unknown="${unknown:+$unknown }$name"
    elif ! tool_is_used_here "$name"; then
      elsewhere="${elsewhere:+$elsewhere }$name"
    fi
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
  if [[ -n $unknown ]]; then
    log warn "config.yml: not tools (not in manifest.yml or hooks/): $unknown"
  fi
  if [[ -n $elsewhere ]]; then
    log warn "config.yml: not used on ${PLATFORM:-this platform}, skipped: $elsewhere"
  fi
  report_passed_check "config.yml: $(grep -c . <<<"$REQUIRED_TOOL_NAMES" || true) required, $(grep -c . <<<"$OTHER_TOOL_NAMES" || true) other tools ($shown)"
}

# Everything in manifest.yml that dotyard would skip or misread: unknown
# fields, unknown platform names, priorities other than high, dests that
# aren't $HOME/…, ~/… or a full path. One yq call, "tool<TAB>problem" lines.
list_manifest_problems() {
  query_yaml '.tools // {} | to_entries | .[] | .key as $t | .value as $v | (
    ($v // {} | keys | .[] | select(. != "priority" and . != "gui" and . != "package" and . != "command" and . != "links" and . != "clone") | $t + "\tunknown field " + . + ":"),
    ($v.priority | select(. != null and . != "high") | $t + "\tpriority: " + (. | tostring) + " (only high exists)"),
    (($v.package, $v.command) | select(tag == "!!map") | keys | .[] | select(. != "arch" and . != "debian" and . != "fedora" and . != "mac" and . != "windows" and . != "linux" and . != "all") | $t + "\tunknown platform " + . + ": (arch, debian, fedora, mac, windows, linux, all)"),
    ($v.links | select(tag == "!!map") | to_entries | .[] | .key as $s | .value | select(tag == "!!map") | keys | .[] | select(. != "arch" and . != "debian" and . != "fedora" and . != "mac" and . != "windows" and . != "linux" and . != "all") | $t + "\tlink " + $s + ": unknown platform " + .),
    ($v.links | select(tag == "!!map") | to_entries | .[] | .key as $s | ((.value | select(tag == "!!str")), (.value | select(tag == "!!map") | .[] | select(. != null))) | select(test("^(\$HOME/|\$\{HOME\}/|~/|/)") | not) | $t + "\tlink " + $s + ": dest " + . + " must start with $HOME/, ~/ or /"),
    ($v.links | select(. != null and tag != "!!map") | $t + "\tlinks: must be a map (path: dest), not " + (. | tag)),
    ($v.clone | select(. != null and tag != "!!map") | $t + "\tclone: must be a map (owner/repo: dest), not " + (. | tag)) )' 2>/dev/null
}

# One tool on this machine: used here or not, link sources there, the hook
# valid bash. -v shows what each resolves to. Returns the problem count.
check_one_tool_quickly() {
  local tool="$1" problems=0 package src dest count=0 hook="$HOOKS_DIR/$1.sh"
  if ! tool_is_used_here "$tool"; then
    log debug "$tool: not used on ${PLATFORM:-this platform}"
    return 0
  fi
  package="$(print_tool_package "$tool")"
  log debug "$tool: package=${package:-<none>} command=$(print_tool_command "$tool")$(tool_has_hook "$tool" && echo " hook=hooks/$tool.sh")"
  if [[ -f $hook ]] && ! bash -n "$hook" 2>/dev/null; then
    log error "$tool: hooks/$tool.sh has a syntax error (bash -n $hook)"
    problems=$((problems + 1))
  fi
  while IFS=$'\t' read -r src dest; do
    count=$((count + 1))
    log debug "$tool: link config/${src:-?} -> $(shown_destination_path "${dest:-?}")"
    if [[ ! -e $(config_source_path "$src") ]]; then
      # Only a tool in config.yml fails: the others aren't linked yet.
      if tool_is_in_config "$tool"; then
        log error "$tool: link source config/$src doesn't exist"
        problems=$((problems + 1))
      else
        log warn "$tool: link source config/$src doesn't exist (not in config.yml)"
      fi
    fi
  done < <(list_tool_links "$tool")
  if [[ $count -eq 0 ]]; then
    log debug "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
  return "$problems"
}

check_all_tools() {
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  local tool count=0 bad=0 unused=0 line problems
  problems="$(list_manifest_problems)" || problems=""
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    log error "manifest.yml: ${line%%$'\t'*}: ${line#*$'\t'}"
  done <<<"$problems"
  while IFS= read -r tool; do
    count=$((count + 1))
    if ! tool_is_used_here "$tool"; then
      unused=$((unused + 1))
    fi
    if ! check_one_tool_quickly "$tool"; then
      bad=$((bad + 1))
    fi
  done < <(list_manifest_tools)
  if [[ -n $problems ]]; then
    bad=$((bad + $(grep -c . <<<"$problems")))
  fi
  if [[ $bad -gt 0 ]]; then
    report_failed_check "tools: $bad problem(s) in $count tools on ${PLATFORM:-this platform}"
  else
    report_passed_check "tools: all $count resolve on ${PLATFORM:-this platform} ($((count - unused)) used here)"
  fi
}

# doctor <tool>: check_one_tool_quickly's checks for one tool, each shown (no -v
# needed), plus where its links stand and its manifest.yml problems. A
# link that isn't in place is a warning: dotyard link fixes it.
check_one_tool_in_detail() {
  local tool="$1" line package command src dest state shown count=0 hook="$HOOKS_DIR/$1.sh"
  while IFS= read -r line; do
    [[ ${line%%$'\t'*} == "$tool" ]] || continue
    report_failed_check "manifest.yml: $tool: ${line#*$'\t'}"
  done < <(list_manifest_problems || true)
  if ! tool_is_used_here "$tool"; then
    log info "$tool: not used on ${PLATFORM:-this platform} (manifest.yml has no package for it here)"
    return 0
  fi
  package="$(print_tool_package "$tool")"
  command="$(print_tool_command "$tool")"
  if [[ -n $package ]]; then
    report_passed_check "$tool: package $package (${PKG_MANAGER:-no package manager}), command $command"
  elif tool_has_hook "$tool"; then
    report_passed_check "$tool: no package here; the hook installs it, or says how (command $command)"
  else
    report_passed_check "$tool: no package here (only checks that $command is there)"
  fi
  if [[ -f $hook ]]; then
    if bash -n "$hook" 2>/dev/null; then
      report_passed_check "$tool: hooks/$tool.sh is valid bash"
    else
      report_failed_check "$tool: hooks/$tool.sh has a syntax error (bash -n $hook)"
    fi
  fi
  while IFS=$'\t' read -r src dest; do
    count=$((count + 1))
    shown="$(shown_destination_path "${dest:-?}")"
    if [[ ! -e $(config_source_path "$src") ]]; then
      # Only a tool in config.yml fails: the others aren't linked yet.
      if tool_is_in_config "$tool"; then
        report_failed_check "$tool: link source config/$src doesn't exist"
      else
        log warn "$tool: link source config/$src doesn't exist (not in config.yml)"
      fi
      continue
    fi
    state="$(_tool_link_state "$tool" "$src" "$dest")"
    case "$state" in
      linked | linked-parent | injected | copied)
        report_passed_check "$tool: config/$src -> $shown ($(describe_link_state "$state" "$(full_destination_path "$dest")"))"
        ;;
      *)
        if tool_is_in_config "$tool"; then
          log warn "$tool: config/$src -> $shown: $(describe_link_state "$state" "$(full_destination_path "$dest")") (dotyard link $tool fixes it)"
        else
          log info "$tool: config/$src -> $shown: $(describe_link_state "$state" "$(full_destination_path "$dest")") (not in config.yml)"
        fi
        ;;
    esac
  done < <(list_tool_links "$tool")
  if [[ $count -eq 0 ]]; then
    log info "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
}

# doctor <tool>: only what that tool needs. Git only when it clones a
# repo; config.yml, the self link, PATH and git signing aren't about it.
run_checks_for_one_tool() {
  local tool="$1"
  check_operating_system
  check_yq
  check_manifest
  if [[ $MANIFEST_IS_VALID == true ]]; then
    if ! tool_exists "$tool"; then
      log error "unknown tool: $tool (tools: $(join_manifest_tool_names))"
      exit 2
    fi
    load_settings
    match_config_to_installed_tools
    if [[ -n $(list_tool_clones "$tool") ]]; then
      check_git
    fi
    check_one_tool_in_detail "$tool"
  fi

  if [[ $FAILED_CHECKS -gt 0 ]]; then
    log error "doctor $tool: $FAILED_CHECKS check(s) failed"
    exit 1
  fi
  log success "doctor $tool: all checks passed"
}

cmd_doctor() {
  if [[ $# -gt 1 ]]; then
    log error "doctor takes at most one tool (got: $*)"
    exit 2
  fi
  if [[ $# -eq 1 ]]; then
    run_checks_for_one_tool "$1"
    return 0
  fi
  check_operating_system
  check_git
  check_yq
  check_manifest
  load_settings
  match_config_to_installed_tools
  check_machine_config
  check_dotyard_command
  check_ssh_agent
  check_all_tools

  if [[ $FAILED_CHECKS -gt 0 ]]; then
    log error "doctor: $FAILED_CHECKS check(s) failed"
    exit 1
  fi
  log success "doctor: all checks passed"
}
