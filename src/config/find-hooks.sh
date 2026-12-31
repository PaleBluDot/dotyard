# Finds the user's hooks in ~/.config/dotyard/hooks/. dotyard comes with none.
#
# A hook is a script of the user, named after a tool. It installs a tool that
# dotyard doesn't support, or does extra steps for one that it does.
# docs/hooks.md explains them, and link/run-hooks.sh runs them.
#
# What is found is kept in variables of the tool, like the rest of its manifest
# (see load-manifest.sh):
#   MANIFEST_tool_<tool>_HOOK           the full path of the hook
#   MANIFEST_tool_<tool>_HAS_HOOK       "1" when the hook is for this platform
#   MANIFEST_tool_<tool>_IS_ONLY_HOOK   "1" when it has no default package, see
#                                       tool_has_only_a_hook

# The tool a hook file is for. Set by set_hook_tool.
HOOK_TOOL=""

# The path of a tool's hook. Set by set_tool_hook.
HOOK_PATH=""

# What a header line of a hook says. Set by set_hook_header_value.
HOOK_HEADER_VALUE=""

# ─── Finding them ───────────────────────────────────────────────────────

# Finds all hooks and keeps them in the variables of their tools. A hook whose
# tool doesn't exist yet makes it a tool. load_tool_names calls this after it has
# found the other tools. So nothing here may call tool_exists: that would start
# reading the tools again.
load_hook_names() {
  local hook_path
  # In an old setup the whole settings folder can be a link to config/dotfiles
  # in the repo. The hooks in there belong to the old dotfiles script.
  if config_folder_links_into_repo; then
    warn_about_hooks_in_repo
    return 0
  fi
  for hook_path in "$HOOKS_DIR"/*; do
    # Without any file, the loop gets the pattern itself.
    if [[ -f $hook_path ]]; then
      keep_hook "$hook_path"
    fi
  done
}

# Warns that the hooks don't run when the settings folder links into the repo.
# Says nothing when there are none.
warn_about_hooks_in_repo() {
  local hook_path shown_folder
  shown_folder="$(shorten_home_path "$CONFIG_DIR")"
  for hook_path in "$HOOKS_DIR"/*; do
    if [[ -f $hook_path ]]; then
      log warn "the hooks in $shown_folder/hooks don't run: $shown_folder links into the dotfiles repo, and the hooks there are the old dotfiles script's. Make $shown_folder a real folder and put your hooks in it"
      return 0
    fi
  done
}

# Keeps one hook in the variables of its tool.
#   $1: the path of the file
keep_hook() {
  local hook_path="$1" hook_variable
  set_hook_tool "$hook_path"
  if [[ -z $HOOK_TOOL ]]; then
    log debug "$(shorten_home_path "$hook_path") isn't a hook; skipped"
    return 0
  fi
  if folder_is_not_a_tool "$HOOK_TOOL"; then
    log warn "skipped the hook $(shorten_home_path "$hook_path"): $HOOK_TOOL is never a tool, because config/$HOOK_TOOL in the repo has another use"
    return 0
  fi
  # The name becomes a part of paths, as in add.
  if ! tool_name_is_valid "$HOOK_TOOL"; then
    log warn "skipped the hook $(shorten_home_path "$hook_path"): $HOOK_TOOL can't be the name of a tool (use letters, numbers, ., _ or -)"
    return 0
  fi
  set_tool_variable_prefix "$HOOK_TOOL"
  hook_variable="${TOOL_VARIABLE_PREFIX}_HOOK"
  # ${!name} reads the variable whose name is in "name".
  if [[ -n ${!hook_variable:-} ]]; then
    log warn "$HOOK_TOOL: more than one hook; $(shorten_home_path "$hook_path") doesn't run, ${!hook_variable##*/} does"
    return 0
  fi
  printf -v "$hook_variable" '%s' "$hook_path"
  if hook_is_for_this_platform "$hook_path"; then
    printf -v "${TOOL_VARIABLE_PREFIX}_HAS_HOOK" '1'
  fi
  if tool_has_only_a_hook "$HOOK_TOOL"; then
    printf -v "${TOOL_VARIABLE_PREFIX}_IS_ONLY_HOOK" '1'
  fi
  if ! is_line_in_list "$HOOK_TOOL" "$MANIFEST_TOOL_NAMES"; then
    MANIFEST_TOOL_NAMES+="$HOOK_TOOL"$'\n'
  fi
}

# Says whether nothing but its hook tells what a tool is: it has no config in the
# dotfiles repo, no manifest that ships with dotyard, and no package in dotyard.conf.
# Its name in a list of dotyard.conf doesn't count, because link puts it there. Such a
# tool can be no program at all, so its name isn't used as a package.
#   $1: the tool
tool_has_only_a_hook() {
  local package_source_variable
  # Not with tool_field_equals: that would start reading the tools again.
  set_tool_variable_prefix "$1"
  package_source_variable="${TOOL_VARIABLE_PREFIX}_SOURCE_package"
  [[ -z ${!package_source_variable:-} && ! -f $SHIPPED_MANIFESTS_FOLDER/$1.conf ]] &&
    [[ -z $DOTYARD_TOOLS || ! -e $DOTYARD_TOOLS/$1 ]]
}

# Puts the tool a hook file is for in HOOK_TOOL: its name, without .sh, .py and
# so on. A file is a hook when it is named exactly like a tool, ends in .sh, or is
# executable. For any other file, such as a backup or notes, HOOK_TOOL is empty.
#   $1: the path of the file
set_hook_tool() {
  local file_name="${1##*/}" name_without_ending
  name_without_ending="${file_name%.*}"
  HOOK_TOOL=""
  case "$file_name" in
    *.bak | *"~") return 0 ;;
  esac
  if is_line_in_list "$file_name" "$MANIFEST_TOOL_NAMES"; then
    # A hook without an ending. Checked first, because the name of a tool can
    # have a dot in it, such as chromium-flags.conf.
    HOOK_TOOL="$file_name"
  elif [[ $file_name == *.sh || -x $1 ]]; then
    HOOK_TOOL="$name_without_ending"
  elif is_line_in_list "$name_without_ending" "$MANIFEST_TOOL_NAMES"; then
    # Notes such as git.md, or a hook such as git.py that can't run yet.
    log warn "$name_without_ending: skipped $(shorten_home_path "$1"), because it isn't executable. If it is a hook: chmod +x $(shorten_home_path "$1")"
  fi
}

# Finds a header line in a hook, such as "# platforms: debian fedora": a comment
# with a name, a colon and a value, in one of the first 30 lines. Puts the value
# in HOOK_HEADER_VALUE, without the spaces around it.
#   $1: the name before the colon: platforms, dry-run or run
#   $2: the path of the hook
# Exit code: 1 when the hook doesn't have the line, or can't be read.
set_hook_header_value() {
  local header_name="$1" hook_path="$2" line line_number=0
  # A comment mark (#, //, -- or ;), the name, and the value. In a variable,
  # because Bash versions disagree on quotes after =~.
  local header_pattern='^[[:space:]]*(#|//|--|;)+[[:space:]]*'"$header_name"':(.*)$'
  HOOK_HEADER_VALUE=""
  if [[ ! -r $hook_path ]]; then
    return 1
  fi
  # The || part reads a last line that has no line break after it.
  while [[ $line_number -lt 30 ]] && { IFS= read -r line || [[ -n $line ]]; }; do
    line_number=$((line_number + 1))
    if [[ $line =~ $header_pattern ]]; then
      # Without the \r that Windows editors put at the end of a line. "read"
      # takes off the spaces.
      line="${BASH_REMATCH[2]%$'\r'}"
      read -r HOOK_HEADER_VALUE <<<"$line"
      return 0
    fi
  done <"$hook_path"
  return 1
}

# Says whether a hook is for this platform. Without a platforms line it always is.
#   $1: the path of the hook
hook_is_for_this_platform() {
  local platform_name
  local -a platform_names=()
  if ! set_hook_header_value platforms "$1"; then
    return 0
  fi
  # One array item per word.
  read -r -a platform_names <<<"$HOOK_HEADER_VALUE"
  for platform_name in ${platform_names[@]+"${platform_names[@]}"}; do
    # PLATFORM_KEYS is, for example, "debian linux all".
    if list_has_word "$PLATFORM_KEYS" "$platform_name"; then
      return 0
    fi
  done
  return 1
}

# ─── Questions about them ───────────────────────────────────────────────

# Puts the path of a tool's hook in HOOK_PATH, also when the hook is for another
# platform. Empty when the tool has none.
#   $1: the tool
set_tool_hook() {
  local path_variable
  load_manifest
  set_tool_variable_prefix "$1"
  path_variable="${TOOL_VARIABLE_PREFIX}_HOOK"
  HOOK_PATH="${!path_variable:-}"
}
