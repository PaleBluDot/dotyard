# The doctor command: checks what dotyard needs and fixes what it can.
#
# Each check prints one line. Failed checks are counted in DOCTOR_FAILED, which
# decides the exit code.

DOCTOR_FAILED=0
YQ_OK=false

_check_ok()   { log success "$1"; }
# $((x + 1)) instead of ((x++)): ((x++)) returns 1 when x was 0, and
# set -e would end the script right there.
_check_fail() { log error "$1"; DOCTOR_FAILED=$((DOCTOR_FAILED + 1)); }

_doctor_os() {
  case "$DOTYARD_OS" in
    "")
      _check_fail "OS: not supported ($(uname -s))"
      ;;
    linux)
      if [[ -n $DISTRO_ID ]]; then
        _check_ok "OS: linux, $DOTYARD_DISTRO (package manager: $PKG_MANAGER)"
      else
        _check_fail "OS: linux, but this distro isn't supported ($DOTYARD_DISTRO)"
      fi
      ;;
    *)
      _check_ok "OS: $DOTYARD_OS"
      ;;
  esac
}

# Why a prerequisite is still missing after _doctor_install.
_missing_reason() {
  if [[ $DRY_RUN == true ]]; then
    echo "not installed (dry run: nothing was installed)"
  else
    echo "not installed"
  fi
}

_doctor_git() {
  if ! command -v git >/dev/null 2>&1; then
    _doctor_install git || true
    if ! command -v git >/dev/null 2>&1; then
      _check_fail "git: $(_missing_reason)"
      return 0
    fi
  fi
  _check_ok "git: $(git --version) at $(command -v git)"
}

# Two different tools are called yq. The plan needs mikefarah/yq (Go, v4);
# the Python one (kislyuk/yq) has a different syntax.
_doctor_yq() {
  if ! command -v yq >/dev/null 2>&1; then
    _doctor_install yq || true
    if ! command -v yq >/dev/null 2>&1; then
      _check_fail "yq: $(_missing_reason) (needs mikefarah/yq v4)"
      return 0
    fi
  fi

  local version
  version="$(yq --version 2>&1 || true)"
  log debug "yq --version: $version"

  case "$version" in
    *mikefarah*)
      YQ_OK=true
      _check_ok "yq: $version at $(command -v yq)"
      ;;
    *)
      # Not replaced automatically: both install a command called yq.
      _check_fail "yq: $(command -v yq) is not mikefarah/yq ($version); remove it, then run doctor again"
      ;;
  esac
}

CONFIG_OK=false

# manifest.yml: there, valid YAML, read.
_doctor_config() {
  if [[ -z $DOTYARD_REPO ]]; then
    _check_fail "manifest.yml: DOTYARD_REPO isn't set, and there's no dotfiles repo behind ~/.local/bin/dotfiles or at $(_tilde "$SUGGESTED_REPO_DIR")"
    return 0
  fi
  if [[ ! -f $DOTYARD_TOOLS ]]; then
    _check_fail "manifest.yml: not found at $DOTYARD_TOOLS"
    return 0
  fi
  if [[ $YQ_OK != true ]]; then
    _check_fail "manifest.yml: can't check it without mikefarah/yq"
    return 0
  fi
  # 2>&1 >/dev/null: keep only the error text, throw the parsed output away.
  local err
  if ! err="$(yq eval '.' "$DOTYARD_TOOLS" 2>&1 >/dev/null)"; then
    _check_fail "manifest.yml: invalid YAML: $err"
    return 0
  fi
  _cfg_load
  if [[ $CFG_LOADED != true ]]; then
    _check_fail "manifest.yml: yq can't read its tools: (is it a map of tools?)"
    return 0
  fi
  CONFIG_OK=true
  local hooks=0 hook
  for hook in "$HOOKS_DIR"/*.sh; do
    [[ -f $hook ]] && hooks=$((hooks + 1))
  done
  _check_ok "manifest.yml: valid YAML, $(grep -c . <<<"$CFG_TOOLS") tools, $hooks hooks ($DOTYARD_TOOLS)"
  if [[ -f $DOTYARD_REPO/config/dotfiles/config.yaml ]]; then
    log warn "config/dotfiles/config.yaml is the old layout; manifest.yml replaced it (#51). Delete it once config.yml is written"
  fi
}

# config.yml: this machine's file (written by load_settings when it was
# missing), valid, and only names of tools used here.
_doctor_machine() {
  if [[ $CONFIG_OK != true ]]; then
    return 0
  fi
  local shown
  shown="$(_tilde "$DOTYARD_CONFIG")"
  if [[ -L $CONFIG_DIR && $(_physical "$CONFIG_DIR") == "$(_physical "$DOTYARD_REPO/config/dotfiles")" ]]; then
    if [[ $DRY_RUN == true ]]; then
      log info "config.yml: $(_tilde "$CONFIG_DIR") still links into the repo (dry run; doctor without -d makes it a real folder)"
    else
      _check_fail "config.yml: $(_tilde "$CONFIG_DIR") links into the repo; it must be a real folder"
    fi
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    if [[ $DRY_RUN == true ]]; then
      log info "config.yml: not there yet (dry run; doctor without -d writes it)"
    else
      _check_fail "config.yml: not found at $shown"
    fi
    return 0
  fi
  local err
  if ! err="$(yq eval '.' "$DOTYARD_CONFIG" 2>&1 >/dev/null)"; then
    _check_fail "config.yml: invalid YAML: $err"
    return 0
  fi
  if [[ -n $(yq eval '(.required // [] | select(tag != "!!seq")), (.tools // [] | select(tag != "!!seq"))' "$DOTYARD_CONFIG" 2>/dev/null) ]]; then
    _check_fail "config.yml: required: and tools: must be lists (required: [git, zsh])"
    return 0
  fi
  local name unknown="" elsewhere=""
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    if ! _tool_exists "$name"; then
      unknown="${unknown:+$unknown }$name"
    elif ! _tool_is_used_here "$name"; then
      elsewhere="${elsewhere:+$elsewhere }$name"
    fi
  done <<<"$CFG_REQUIRED$CFG_USED"
  if [[ -n $unknown ]]; then
    log warn "config.yml: not tools (not in manifest.yml or hooks/): $unknown"
  fi
  if [[ -n $elsewhere ]]; then
    log warn "config.yml: not used on ${PLATFORM:-this platform}, skipped: $elsewhere"
  fi
  _check_ok "config.yml: $(grep -c . <<<"$CFG_REQUIRED" || true) required, $(grep -c . <<<"$CFG_USED" || true) other tools ($shown)"
}

# Everything in manifest.yml that dotyard would skip or misread: unknown
# fields, unknown platform names, priorities other than high, dests that
# aren't $HOME/…, ~/… or a full path. One yq call, "tool<TAB>problem" lines.
_doctor_yml_problems() {
  _yq '.tools // {} | to_entries | .[] | .key as $t | .value as $v | (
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
_doctor_tool() {
  local tool="$1" problems=0 package src dest count=0 hook="$HOOKS_DIR/$1.sh"
  if ! _tool_is_used_here "$tool"; then
    log debug "$tool: not used on ${PLATFORM:-this platform}"
    return 0
  fi
  package="$(tool_package "$tool")"
  log debug "$tool: package=${package:-<none>} command=$(tool_command "$tool")$(_tool_has_hook "$tool" && echo " hook=hooks/$tool.sh")"
  if [[ -f $hook ]] && ! bash -n "$hook" 2>/dev/null; then
    log error "$tool: hooks/$tool.sh has a syntax error (bash -n $hook)"
    problems=$((problems + 1))
  fi
  while IFS=$'\t' read -r src dest; do
    count=$((count + 1))
    log debug "$tool: link config/${src:-?} -> $(_dest_shown "${dest:-?}")"
    if [[ ! -e $(_src_path "$src") ]]; then
      # Only a tool in config.yml fails: the others aren't linked yet.
      if _tool_is_listed "$tool"; then
        log error "$tool: link source config/$src doesn't exist"
        problems=$((problems + 1))
      else
        log warn "$tool: link source config/$src doesn't exist (not in config.yml)"
      fi
    fi
  done < <(tool_links "$tool")
  if [[ $count -eq 0 ]]; then
    log debug "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
  return "$problems"
}

_doctor_tools() {
  if [[ $CONFIG_OK != true ]]; then
    return 0
  fi
  local tool count=0 bad=0 unused=0 line problems
  problems="$(_doctor_yml_problems)" || problems=""
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    log error "manifest.yml: ${line%%$'\t'*}: ${line#*$'\t'}"
  done <<<"$problems"
  while IFS= read -r tool; do
    count=$((count + 1))
    if ! _tool_is_used_here "$tool"; then
      unused=$((unused + 1))
    fi
    if ! _doctor_tool "$tool"; then
      bad=$((bad + 1))
    fi
  done < <(manifest_tools)
  if [[ -n $problems ]]; then
    bad=$((bad + $(grep -c . <<<"$problems")))
  fi
  if [[ $bad -gt 0 ]]; then
    _check_fail "tools: $bad problem(s) in $count tools on ${PLATFORM:-this platform}"
  else
    _check_ok "tools: all $count resolve on ${PLATFORM:-this platform} ($((count - unused)) used here)"
  fi
}

# doctor <tool>: _doctor_tool's checks for one tool, each shown (no -v
# needed), plus where its links stand and its manifest.yml problems. A
# link that isn't in place is a warning: dotyard link fixes it.
_doctor_tool_detail() {
  local tool="$1" line package command src dest state shown count=0 hook="$HOOKS_DIR/$1.sh"
  while IFS= read -r line; do
    [[ ${line%%$'\t'*} == "$tool" ]] || continue
    _check_fail "manifest.yml: $tool: ${line#*$'\t'}"
  done < <(_doctor_yml_problems || true)
  if ! _tool_is_used_here "$tool"; then
    log info "$tool: not used on ${PLATFORM:-this platform} (manifest.yml has no package for it here)"
    return 0
  fi
  package="$(tool_package "$tool")"
  command="$(tool_command "$tool")"
  if [[ -n $package ]]; then
    _check_ok "$tool: package $package (${PKG_MANAGER:-no package manager}), command $command"
  elif _tool_has_hook "$tool"; then
    _check_ok "$tool: no package here; the hook installs it, or says how (command $command)"
  else
    _check_ok "$tool: no package here (only checks that $command is there)"
  fi
  if [[ -f $hook ]]; then
    if bash -n "$hook" 2>/dev/null; then
      _check_ok "$tool: hooks/$tool.sh is valid bash"
    else
      _check_fail "$tool: hooks/$tool.sh has a syntax error (bash -n $hook)"
    fi
  fi
  while IFS=$'\t' read -r src dest; do
    count=$((count + 1))
    shown="$(_dest_shown "${dest:-?}")"
    if [[ ! -e $(_src_path "$src") ]]; then
      # Only a tool in config.yml fails: the others aren't linked yet.
      if _tool_is_listed "$tool"; then
        _check_fail "$tool: link source config/$src doesn't exist"
      else
        log warn "$tool: link source config/$src doesn't exist (not in config.yml)"
      fi
      continue
    fi
    state="$(_tool_link_state "$tool" "$src" "$dest")"
    case "$state" in
      linked | linked-parent | injected | copied)
        _check_ok "$tool: config/$src -> $shown ($(_link_state_text "$state" "$(_dest_path "$dest")"))"
        ;;
      *)
        if _tool_is_listed "$tool"; then
          log warn "$tool: config/$src -> $shown: $(_link_state_text "$state" "$(_dest_path "$dest")") (dotyard link $tool fixes it)"
        else
          log info "$tool: config/$src -> $shown: $(_link_state_text "$state" "$(_dest_path "$dest")") (not in config.yml)"
        fi
        ;;
    esac
  done < <(tool_links "$tool")
  if [[ $count -eq 0 ]]; then
    log info "$tool: nothing to link on ${PLATFORM:-this platform}"
  fi
}

# doctor <tool>: only what that tool needs. Git only when it clones a
# repo; config.yml, the self link, PATH and git signing aren't about it.
_doctor_one() {
  local tool="$1"
  _doctor_os
  _doctor_yq
  _doctor_config
  if [[ $CONFIG_OK == true ]]; then
    if ! _tool_exists "$tool"; then
      log error "unknown tool: $tool (tools: $(_tool_names))"
      exit 2
    fi
    load_settings
    _config_sync
    if [[ -n $(tool_clones "$tool") ]]; then
      _doctor_git
    fi
    _doctor_tool_detail "$tool"
  fi

  if [[ $DOCTOR_FAILED -gt 0 ]]; then
    log error "doctor $tool: $DOCTOR_FAILED check(s) failed"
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
    _doctor_one "$1"
    return 0
  fi
  _doctor_os
  _doctor_git
  _doctor_yq
  _doctor_config
  load_settings
  _config_sync
  _doctor_machine
  _doctor_self_links
  _doctor_ssh
  _doctor_tools

  if [[ $DOCTOR_FAILED -gt 0 ]]; then
    log error "doctor: $DOCTOR_FAILED check(s) failed"
    exit 1
  fi
  log success "doctor: all checks passed"
}
