# Finds the hooks, and works out which of them run on this machine.
#
# A tool can have two hooks: a general one that ships with dotyard, in its
# hooks/ folder, and a personal one of the user, in ~/.config/dotyard/hooks/.
# docs/hooks.md explains them. link/run-hooks.sh runs them.
#
# What is found is kept in variables of the tool, like the rest of its manifest
# (see load-manifest.sh). <WHOSE> is GENERAL or PERSONAL:
#   MANIFEST_tool_<tool>_<WHOSE>_HOOK         the full path of the hook
#   MANIFEST_tool_<tool>_<WHOSE>_HOOK_STATE   "runs", "off" when dotyard.conf
#                                             turns it off, or "other-platform"
#   MANIFEST_tool_<tool>_HAS_HOOK             "1" when at least one of them runs
#   MANIFEST_tool_<tool>_IS_ONLY_HOOK         "1" when nothing but a hook makes
#                                             it a tool

# The folder with the general hooks. Empty when there is none next to this
# dotyard. Set by load_hook_names.
GENERAL_HOOKS_DIR=""

# The tools whose general hook is turned off in dotyard.conf, one per line.
TURNED_OFF_HOOKS=""

# true when dotyard.conf has a mistake in it. Then it isn't sure which general
# hooks the user turned off, so none of them may run.
HOOK_SETTINGS_ARE_WRONG=false

# The tool a hook file is for. Set by set_hook_tool.
HOOK_TOOL=""

# The platforms a hook is for, with spaces between. Set by set_hook_platforms.
HOOK_PLATFORMS=""

# The path and the state of one hook. Set by set_tool_hook.
HOOK_PATH=""
HOOK_STATE=""

# How a platforms line looks: a comment mark (#, //, -- or ;), "platforms:" and
# the names. scripts/check-manifests has the same pattern.
readonly HOOK_PLATFORMS_PATTERN='^[[:space:]]*(#|//|--|;)+[[:space:]]*platforms:(.*)$'

# ─── Finding them ───────────────────────────────────────────────────────

# Finds all hooks and keeps them in the variables of their tools. load_manifest
# calls this after it has read the tools.
load_hook_names() {
  GENERAL_HOOKS_DIR=""
  # A dotyard file on its own has no general hooks, and that is no mistake. So
  # look first: print_shipped_files_folder shows an error when there are none.
  if [[ -n $DOTYARD_FOLDER ]] &&
    [[ -d $DOTYARD_FOLDER/manifests || -d $DOTYARD_FOLDER/../share/dotyard/manifests ]]; then
    GENERAL_HOOKS_DIR="$(print_shipped_files_folder)/hooks"
  fi
  load_turned_off_hooks
  load_hooks_in_folder GENERAL "$GENERAL_HOOKS_DIR"
  # In an old setup the whole settings folder can be a link to config/dotfiles
  # in the repo. The hooks in there belong to the old dotfiles script.
  if ! config_folder_links_into_repo; then
    load_hooks_in_folder PERSONAL "$PERSONAL_HOOKS_DIR"
  fi
}

# Reads which general hooks are turned off, from [[hooks]] in dotyard.conf, and
# puts them in TURNED_OFF_HOOKS. Shows every mistake in the file.
load_turned_off_hooks() {
  local conf_lines mistake line_number conf_tool section platform key value
  TURNED_OFF_HOOKS=""
  HOOK_SETTINGS_ARE_WRONG=false
  if [[ ! -f $DOTYARD_CONF_FILE ]]; then
    return 0
  fi
  if ! conf_lines="$(read_conf_file "$DOTYARD_CONF_FILE" settings 2>/dev/null)"; then
    HOOK_SETTINGS_ARE_WRONG=true
    # Read it again for the mistakes alone, which are on standard error.
    while IFS= read -r mistake; do
      log error "$mistake"
    done < <(read_conf_file "$DOTYARD_CONF_FILE" settings 2>&1 >/dev/null || true)
  fi
  while IFS="$CONF_SEPARATOR" read -r line_number conf_tool section platform key value; do
    # The line of the section itself has no key.
    if [[ $section != hooks || -z $key ]]; then
      continue
    fi
    if [[ $value == off ]]; then
      TURNED_OFF_HOOKS+="$key"$'\n'
    else
      # "bash = no" most likely means off too, so don't guess.
      HOOK_SETTINGS_ARE_WRONG=true
      log error "$DOTYARD_CONF_FILE:$line_number: $key = $value: only \"off\" is possible in [[hooks]]"
    fi
  done <<<"$conf_lines"
}

# Keeps every hook in a folder in the variables of its tool. A hook whose tool
# doesn't exist yet makes it a tool.
#   $1: whose hooks they are: GENERAL or PERSONAL
#   $2: the folder. It doesn't have to exist.
load_hooks_in_folder() {
  local whose="$1" hooks_folder="$2" hook_path hook_variable hook_state
  for hook_path in "$hooks_folder"/*; do
    # Without any file, the loop gets the pattern itself.
    if [[ -z $hooks_folder || ! -f $hook_path ]]; then
      continue
    fi
    set_hook_tool "$hook_path"
    if [[ -z $HOOK_TOOL ]]; then
      log debug "$(shorten_home_path "$hook_path") isn't a hook; skipped"
      continue
    fi
    set_tool_variable_prefix "$HOOK_TOOL"
    hook_variable="${TOOL_VARIABLE_PREFIX}_${whose}_HOOK"
    # ${!name} reads the variable whose name is in "name".
    if [[ -n ${!hook_variable:-} ]]; then
      log warn "$HOOK_TOOL: more than one hook in $(shorten_home_path "$hooks_folder"); $(shorten_home_path "$hook_path") doesn't run, ${!hook_variable##*/} does"
      continue
    fi

    hook_state=runs
    if [[ $whose == GENERAL ]] && is_line_in_list "$HOOK_TOOL" "$TURNED_OFF_HOOKS"; then
      hook_state=off
    elif ! hook_is_for_this_platform "$hook_path"; then
      hook_state=other-platform
    fi
    printf -v "$hook_variable" '%s' "$hook_path"
    printf -v "${hook_variable}_STATE" '%s' "$hook_state"
    if [[ $hook_state == runs ]]; then
      printf -v "${TOOL_VARIABLE_PREFIX}_HAS_HOOK" '1'
    fi
    if ! tool_exists "$HOOK_TOOL"; then
      printf -v "${TOOL_VARIABLE_PREFIX}_IS_ONLY_HOOK" '1'
      MANIFEST_TOOL_NAMES+="$HOOK_TOOL"$'\n'
    fi
  done
}

# Puts the tool a hook file is for in HOOK_TOOL: its name, without .sh, .py and
# so on. Empty when the file isn't a hook, such as a backup or a README.
#   $1: the path of the file
set_hook_tool() {
  local file_name="${1##*/}" name_without_ending
  name_without_ending="${file_name%.*}"
  HOOK_TOOL=""
  case "$file_name" in
    *.bak | *"~") return 0 ;;
  esac
  if tool_exists "$file_name"; then
    # A hook without an ending. Checked first, because the name of a tool can
    # have a dot in it, such as chromium-flags.conf.
    HOOK_TOOL="$file_name"
  elif [[ $file_name == *.sh || -x $1 ]] || tool_exists "$name_without_ending"; then
    # A file that isn't executable yet also counts when its tool exists. Then
    # running it says what is wrong.
    HOOK_TOOL="$name_without_ending"
  fi
}

# Puts the names on the platforms line of a hook in HOOK_PLATFORMS. The line has
# to be one of the first 30. Without it, the hook is for all platforms.
#   $1: the path of the hook
set_hook_platforms() {
  local line line_number=0
  HOOK_PLATFORMS=all
  # check-hook-file.sh reports a hook that can't be read, before it would run.
  if [[ ! -r $1 ]]; then
    return 0
  fi
  # The || part reads a last line that has no line break after it.
  while [[ $line_number -lt 30 ]] && { IFS= read -r line || [[ -n $line ]]; }; do
    line_number=$((line_number + 1))
    if [[ $line =~ $HOOK_PLATFORMS_PATTERN ]]; then
      # Without the \r that Windows editors put at the end of a line.
      HOOK_PLATFORMS="${BASH_REMATCH[2]%$'\r'}"
      return 0
    fi
  done <"$1"
}

# Says whether a hook runs on this platform.
#   $1: the path of the hook
hook_is_for_this_platform() {
  local platform_name
  local -a platform_names=()
  set_hook_platforms "$1"
  # One array item per word.
  read -r -a platform_names <<<"$HOOK_PLATFORMS"
  for platform_name in ${platform_names[@]+"${platform_names[@]}"}; do
    # PLATFORM_KEYS is, for example, "debian linux all".
    if list_has_word "$PLATFORM_KEYS" "$platform_name"; then
      return 0
    fi
  done
  return 1
}

# ─── Questions about them ───────────────────────────────────────────────

# Puts the path and the state of one hook of a tool in HOOK_PATH and HOOK_STATE.
# Both are empty when the tool doesn't have that hook.
#   $1: the tool
#   $2: whose hook: GENERAL or PERSONAL
set_tool_hook() {
  local path_variable state_variable
  load_manifest
  set_tool_variable_prefix "$1"
  path_variable="${TOOL_VARIABLE_PREFIX}_$2_HOOK"
  state_variable="${path_variable}_STATE"
  HOOK_PATH="${!path_variable:-}"
  HOOK_STATE="${!state_variable:-}"
}

# Prints which hooks a tool has, for the lists: "general", "personal", "both", or
# "-" for none. A hook that doesn't run here has the reason after it, such as
# "general (off), personal".
#   $1: the tool
print_tool_hooks() {
  local tool="$1" general_hook="" personal_hook=""
  set_tool_hook "$tool" GENERAL
  case "$HOOK_STATE" in
    runs) general_hook="general" ;;
    off) general_hook="general (off)" ;;
    other-platform) general_hook="general (not here)" ;;
  esac
  set_tool_hook "$tool" PERSONAL
  case "$HOOK_STATE" in
    runs) personal_hook="personal" ;;
    other-platform) personal_hook="personal (not here)" ;;
  esac
  if [[ $general_hook == general && $personal_hook == personal ]]; then
    echo both
  elif [[ -n $general_hook && -n $personal_hook ]]; then
    echo "$general_hook, $personal_hook"
  elif [[ -n $general_hook$personal_hook ]]; then
    echo "$general_hook$personal_hook"
  else
    echo "-"
  fi
}

# Prints why a hook doesn't run here, for messages. Nothing when it does.
#   $1: its state, from set_tool_hook
explain_hook_state() {
  case "$1" in
    off) echo "turned off in dotyard.conf" ;;
    other-platform) echo "not for ${PLATFORM:-this platform}" ;;
  esac
}

# Prints how many tools have a hook of one kind.
#   $1: whose hooks: GENERAL or PERSONAL
count_hooks() {
  local tool hook_count=0
  while IFS= read -r tool; do
    set_tool_hook "$tool" "$1"
    if [[ -n $HOOK_PATH ]]; then
      hook_count=$((hook_count + 1))
    fi
  done < <(list_manifest_tools)
  echo "$hook_count"
}

# Prints the tools under [[hooks]] in dotyard.conf that have no general hook, one
# per line. That is most likely a typing mistake.
list_turned_off_hooks_without_a_file() {
  local tool
  while IFS= read -r tool; do
    set_tool_hook "$tool" GENERAL
    if [[ -n $tool && -z $HOOK_PATH ]]; then
      echo "$tool"
    fi
  done <<<"$TURNED_OFF_HOOKS"
}
