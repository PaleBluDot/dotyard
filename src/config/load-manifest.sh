# Reads what dotyard knows about every tool, once per run.
#
# A tool is a folder or a file in the config/ folder of the dotfiles repo, a tool
# in the user's dotyard.conf, or a hook. Each field of a tool comes from the
# first of these that has it:
#   1. dotyard.conf, in sections such as [[git.link]]
#   2. manifests/<tool>.conf, which ships with dotyard
#   3. the default, which the functions in tool-manifest-fields.sh fill in
# docs/manifest.md explains the fields.
#
# Every tool has its own variables. Bash 3.2 has no lists with names, so the
# tool's name is part of the variable's name:
#   MANIFEST_tool_<tool>_SOURCE_<field>      where the field comes from: user or
#                                            shipped. Not set = the default.
#   MANIFEST_tool_<tool>_VALUE_<field>       platforms, priority or gui
#   MANIFEST_tool_<tool>_PACKAGE_<manager>   "=" and the package, or packages with
#                                            spaces between
#   MANIFEST_tool_<tool>_COMMAND_<manager>   "=" and the command. <manager> is
#                                            "all" for the one in [[tool]].
#   MANIFEST_tool_<tool>_LINKS               lines of: path, platform, destination
#   MANIFEST_tool_<tool>_CLONES              lines of: repo and destination
#   MANIFEST_tool_<tool>_HAS_HOOK            "1" when hooks/<tool>.sh exists
#   MANIFEST_tool_<tool>_IS_SET_UP           "1" when it is in config/ or in
#                                            dotyard.conf, and not only a hook

# true once the manifests have been read.
MANIFEST_LOADED=false

# Every tool, one per line, in alphabetical order.
MANIFEST_TOOL_NAMES=""

# Folders in config/ that aren't tools: they hold files that tools share or that
# belong to dotyard and the old dotfiles script. A section for one of them in
# dotyard.conf still makes it a tool.
readonly FOLDERS_THAT_ARE_NOT_TOOLS="dotfiles dotyard op shell theme"

# Goes between the fields of a line. Not a tab: read sees several tabs as one,
# so an empty field would be lost.
readonly FIELD_SEPARATOR=$'\x1f'

# Set by set_variable_name_part.
VARIABLE_NAME_PART=""

# Set by set_tool_variable_prefix, and the tool it was set for.
TOOL_VARIABLE_PREFIX=""
TOOL_VARIABLE_PREFIX_FOR=""

# Turns a name into something a variable name can have, and puts it in
# VARIABLE_NAME_PART. Letters and digits stay. Anything else becomes _ and its
# character code: chromium-flags.conf becomes chromium_2dflags_2econf.
#   $1: the name
set_variable_name_part() {
  local name="$1" position character converted_name=""
  # Most names have only letters and digits, so there is nothing to convert.
  if [[ $name != *[!A-Za-z0-9]* ]]; then
    VARIABLE_NAME_PART="$name"
    return 0
  fi
  for ((position = 0; position < ${#name}; position++)); do
    character="${name:position:1}"
    if [[ $character == [!A-Za-z0-9] ]]; then
      # The quote in "'x" makes printf give the code of the character x.
      printf -v character '_%02x' "'$character"
    fi
    converted_name+="$character"
  done
  VARIABLE_NAME_PART="$converted_name"
}

# Puts the start of a tool's variable names in TOOL_VARIABLE_PREFIX, such as
# MANIFEST_tool_git.
#   $1: the tool
set_tool_variable_prefix() {
  # Many questions in a row are about the same tool.
  if [[ $1 == "$TOOL_VARIABLE_PREFIX_FOR" ]]; then
    return 0
  fi
  set_variable_name_part "$1"
  TOOL_VARIABLE_PREFIX_FOR="$1"
  TOOL_VARIABLE_PREFIX="MANIFEST_tool_$VARIABLE_NAME_PART"
}

# Says whether a text can be the name of a tool. The name becomes a part of
# paths, so other characters aren't safe. It can't start with a dot or a dash:
# "add .." must never reach another folder.
#   $1: the text
tool_name_is_valid() {
  [[ $1 =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]]
}

# Keeps one line of a .conf file in the tool's variables, unless a source that
# goes first already has that field.
#   $1: where the line comes from: user or shipped
#   $2: the tool
#   $3: the section: tool, package, command, link or clone
#   $4: the platform of a link, or nothing for every platform
#   $5: the key. Empty on the line of the section itself.
#   $6: the value
keep_manifest_line() {
  local source="$1" tool="$2" section="$3" platform="$4" key="$5" value="$6"
  local field="$section" source_variable lines_variable
  # Every line in [[tool]] is a field of its own. The others are one field each,
  # also when they are empty: an empty [[link]] means no links.
  if [[ $section == tool ]]; then
    field="$key"
  fi
  if [[ -z $key && ($section == tool || $section == command) ]]; then
    return 0
  fi

  set_tool_variable_prefix "$tool"
  source_variable="${TOOL_VARIABLE_PREFIX}_SOURCE_$field"
  # ${!name} reads the variable whose name is in "name".
  if [[ -n ${!source_variable:-} && ${!source_variable} != "$source" ]]; then
    return 0
  fi
  printf -v "$source_variable" '%s' "$source"
  if [[ -z $key ]]; then
    return 0
  fi

  case "$section:$key" in
    tool:command) printf -v "${TOOL_VARIABLE_PREFIX}_COMMAND_all" '=%s' "$value" ;;
    tool:*) printf -v "${TOOL_VARIABLE_PREFIX}_VALUE_$key" '%s' "$value" ;;
    package:*) printf -v "${TOOL_VARIABLE_PREFIX}_PACKAGE_$key" '=%s' "$value" ;;
    command:*) printf -v "${TOOL_VARIABLE_PREFIX}_COMMAND_$key" '=%s' "$value" ;;
    link:*)
      lines_variable="${TOOL_VARIABLE_PREFIX}_LINKS"
      printf -v "$lines_variable" '%s%s\n' "${!lines_variable:-}" "$key$FIELD_SEPARATOR${platform:-all}$FIELD_SEPARATOR$value"
      ;;
    clone:*)
      lines_variable="${TOOL_VARIABLE_PREFIX}_CLONES"
      printf -v "$lines_variable" '%s%s\n' "${!lines_variable:-}" "$key$FIELD_SEPARATOR$value"
      ;;
  esac
}

# Adds a tool that the user has, because of its folder or its section in
# dotyard.conf. A name that isn't valid is skipped, and dotyard doctor reports
# the ones in dotyard.conf.
#   $1: the tool
add_tool_of_user() {
  if tool_name_is_valid "$1"; then
    set_tool_variable_prefix "$1"
    printf -v "${TOOL_VARIABLE_PREFIX}_IS_SET_UP" '1'
    MANIFEST_TOOL_NAMES+="$1"$'\n'
  fi
}

# Reads the tools in the user's dotyard.conf: the names in [[required]] and
# [[tools]], and the sections for one tool. Does nothing without that file.
# Exit code: 1 when the file has a mistake in it. Nothing is kept then.
load_tools_from_dotyard_conf() {
  local conf_lines line_number tool section platform key value
  if [[ ! -f $DOTYARD_CONF_FILE ]]; then
    return 0
  fi
  conf_lines="$(read_conf_file "$DOTYARD_CONF_FILE" settings 2>/dev/null)" || return 1
  while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
    if [[ -n $tool ]]; then
      add_tool_of_user "$tool"
      keep_manifest_line user "$tool" "$section" "$platform" "$key" "$value"
    elif is_name_list "$section" && [[ -n $key ]]; then
      add_tool_of_user "$key"
    fi
  done <<<"$conf_lines"
}

# Says whether a folder in config/ isn't a tool.
#   $1: its name
folder_is_not_a_tool() {
  list_has_word "$FOLDERS_THAT_ARE_NOT_TOOLS" "$1"
}

# Finds the tools in the config/ folder of the dotfiles repo. Hidden files, such
# as .gitkeep, aren't tools.
load_tools_from_repo() {
  local config_path tool
  if [[ -z $DOTYARD_TOOLS ]]; then
    return 0
  fi
  for config_path in "$DOTYARD_TOOLS"/*; do
    tool="${config_path##*/}"
    # An empty folder leaves the pattern itself, which doesn't exist.
    if [[ -e $config_path ]] && ! folder_is_not_a_tool "$tool"; then
      add_tool_of_user "$tool"
    fi
  done
}

# Finds the hooks and keeps which tools have one. A tool can be only a hook.
load_hook_names() {
  local hook_path tool high_priority_hooks
  if [[ -z $HOOKS_DIR || ! -d $HOOKS_DIR ]]; then
    return 0
  fi
  # A hook can have a line PRIORITY=high. One grep for all hooks is faster.
  high_priority_hooks="$(grep -l '^PRIORITY=high' "$HOOKS_DIR"/*.sh 2>/dev/null)" || true
  for hook_path in "$HOOKS_DIR"/*.sh; do
    # Without any hook, the loop gets the pattern itself.
    [[ -f $hook_path ]] || continue
    # Only the file name, without .sh.
    tool="${hook_path##*/}"
    tool="${tool%.sh}"
    set_tool_variable_prefix "$tool"
    printf -v "${TOOL_VARIABLE_PREFIX}_HAS_HOOK" '1'
    if is_line_in_list "$hook_path" "$high_priority_hooks"; then
      keep_manifest_line user "$tool" tool "" priority high
    fi
    MANIFEST_TOOL_NAMES+="$tool"$'\n'
  done
}

# Reads the manifest that ships with dotyard for one tool, when there is one.
#   $1: the tool
load_shipped_manifest() {
  local tool="$1" manifest_path="$SHIPPED_MANIFESTS_FOLDER/$1.conf"
  local conf_lines line_number no_tool section platform key value
  if [[ ! -f $manifest_path ]]; then
    return 0
  fi
  # scripts/check-manifests finds mistakes before a release. A line that this
  # dotyard doesn't know is skipped.
  conf_lines="$(read_conf_file "$manifest_path" manifest 2>/dev/null)" || true
  while IFS="$CONF_SEPARATOR" read -r line_number no_tool section platform key value; do
    if [[ -n $section ]]; then
      keep_manifest_line shipped "$tool" "$section" "$platform" "$key" "$value"
    fi
  done <<<"$conf_lines"
}

# The folder with the manifests that ship with dotyard. Set by load_manifest.
SHIPPED_MANIFESTS_FOLDER=""

# Reads everything about the tools, if that wasn't done yet. MANIFEST_LOADED
# stays false when the shipped manifests aren't there or dotyard.conf has a
# mistake in it. Going on without them would link configs to the wrong place.
load_manifest() {
  local shipped_files_folder tool
  if [[ $MANIFEST_LOADED == true ]]; then
    return 0
  fi
  # require_manifest shows the error message, for the commands that need this.
  shipped_files_folder="$(print_shipped_files_folder 2>/dev/null)" || return 0
  SHIPPED_MANIFESTS_FOLDER="$shipped_files_folder/manifests"
  load_tools_from_dotyard_conf || return 0
  load_tools_from_repo
  load_hook_names
  if [[ -n $MANIFEST_TOOL_NAMES ]]; then
    # A tool can be in more than one place. LC_ALL=C: the same order everywhere.
    MANIFEST_TOOL_NAMES="$(printf '%s' "$MANIFEST_TOOL_NAMES" | LC_ALL=C sort -u)"$'\n'
  fi
  while IFS= read -r tool; do
    if [[ -n $tool ]]; then
      load_shipped_manifest "$tool"
    fi
  done <<<"$MANIFEST_TOOL_NAMES"
  load_remembered_packages
  MANIFEST_LOADED=true
}

# Forgets everything about the tools and reads it again. For when the files may
# have changed: after a pull in update, and after add has written something.
reload_manifest() {
  local variable_name
  # compgen -v prints the names of all variables that start with this.
  for variable_name in $(compgen -v MANIFEST_tool_) $(compgen -v LINK_SOURCE_CONTENT_); do
    unset "$variable_name"
  done
  MANIFEST_LOADED=false
  MANIFEST_TOOL_NAMES=""
  TOOL_VARIABLE_PREFIX_FOR=""
  load_manifest
}
