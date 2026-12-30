# Reads manifest.yml and the hooks, once per run.
#
# Everything comes out of one call to yq and is kept in variables, because yq is
# slow to start: one call per question would take minutes on the setup screen.
#
# Every tool has its own variables. Bash 3.2 has no lists with names, so the
# tool's name is part of the variable's name:
#   MANIFEST_tool_<tool>_PRIORITY             "high" when the tool goes first
#   MANIFEST_tool_<tool>_NEEDS_GRAPHICAL_INTERFACE   "1" for gui: true
#   MANIFEST_tool_<tool>_HAS_PACKAGE          "1" when it has package:
#   MANIFEST_tool_<tool>_HAS_HOOK             "1" when hooks/<tool>.sh exists
#   MANIFEST_tool_<tool>_PACKAGE_<platform>   "=" and the package name, or names
#                                             with spaces between. Only "=" means
#                                             there is nothing to install.
#   MANIFEST_tool_<tool>_COMMAND_<platform>   "=" and the command
#   MANIFEST_tool_<tool>_LINKS                lines of: source, platform and
#                                             destination
#   MANIFEST_tool_<tool>_CLONES               lines of: repo and destination
# <platform> is "all" when the manifest doesn't name one.

# true once manifest.yml has been read.
MANIFEST_LOADED=false

# Every tool, one per line: in the order of manifest.yml, then the tools that
# have only a hook.
MANIFEST_TOOL_NAMES=""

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

# Prints everything dotyard needs from manifest.yml, one record per line with
# tabs between the fields. The first field says what the record is, the second
# is the tool:
#   tool, tool, priority, gui          every tool has one
#   has_package, tool                  it has package:
#   package, tool, platform, names     one for each platform
#   command, tool, platform, command   one for each platform
#   link, tool, source, platform, destination
#   clone, tool, repo, destination
# Exit code: not 0 when yq can't read the file.
print_manifest_records() {
  # Two things about yq to know before changing this:
  # - The list after "as $fields |" has to be in ( ), or only its first item can
  #   use $fields.
  # - Every item has to use the current value (.). One that only has fixed text
  #   and $names is printed even when the select before it found nothing.
  query_yaml '.tools // {} | to_entries | .[] | .key as $tool | .value as $fields | (
    ("tool\t" + $tool + "\t" + (($fields.priority // "") | tostring) + "\t" + (($fields.gui // false) | tostring)),
    ($fields.package | select(tag == "!!map" or tag == "!!str" or tag == "!!seq") | "has_package\t" + $tool + "\t" + (. | tag)),
    ($fields.package | select(tag == "!!str") | "package\t" + $tool + "\tall\t" + .),
    ($fields.package | select(tag == "!!seq") | "package\t" + $tool + "\tall\t" + join(" ")),
    ($fields.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) == "!!seq") | "package\t" + $tool + "\t" + .key + "\t" + (.value | join(" "))),
    ($fields.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) == "!!null") | "package\t" + $tool + "\t" + .key + "\t"),
    ($fields.package | select(tag == "!!map") | to_entries | .[] | select((.value | tag) != "!!seq" and (.value | tag) != "!!null" and (.value | tag) != "!!map") | "package\t" + $tool + "\t" + .key + "\t" + (.value | tostring)),
    ($fields.command | select(tag == "!!str") | "command\t" + $tool + "\tall\t" + .),
    ($fields.command | select(tag == "!!map") | to_entries | .[] | "command\t" + $tool + "\t" + .key + "\t" + (.value | tostring)),
    ($fields.links | select(tag == "!!map") | to_entries | .[] | .key as $source |
      ((.value | select(tag == "!!str") | "link\t" + $tool + "\t" + $source + "\tall\t" + .),
       (.value | select(tag == "!!map") | to_entries | .[] | "link\t" + $tool + "\t" + $source + "\t" + .key + "\t" + ((.value // "") | tostring)))),
    ($fields.clone | select(tag == "!!map") | to_entries | .[] | "clone\t" + $tool + "\t" + .key + "\t" + ((.value // "") | tostring)) )' 2>/dev/null
}

# Keeps one record from print_manifest_records in the tool's variables.
#   $1: the kind of record
#   $2: the tool
#   $3, $4, $5: the other fields, see print_manifest_records
keep_manifest_record() {
  local kind="$1" tool="$2" lines_variable
  set_tool_variable_prefix "$tool"
  case "$kind" in
    tool)
      local priority="$3" needs_graphical_interface="$4"
      MANIFEST_TOOL_NAMES+="$tool"$'\n'
      if [[ $priority == high ]]; then
        printf -v "${TOOL_VARIABLE_PREFIX}_PRIORITY" 'high'
      fi
      if [[ $needs_graphical_interface == true ]]; then
        printf -v "${TOOL_VARIABLE_PREFIX}_NEEDS_GRAPHICAL_INTERFACE" '1'
      fi
      ;;
    has_package) printf -v "${TOOL_VARIABLE_PREFIX}_HAS_PACKAGE" '1' ;;
    package | command)
      local platform="$3" value="$4" field_name=PACKAGE
      if [[ $kind == command ]]; then
        field_name=COMMAND
      fi
      # The platform becomes part of a variable name. One that can't be is a
      # mistake in manifest.yml, and dotyard doctor reports it.
      if [[ $platform =~ ^[A-Za-z0-9_]+$ ]]; then
        printf -v "${TOOL_VARIABLE_PREFIX}_${field_name}_$platform" '=%s' "$value"
      fi
      ;;
    link)
      # ${!name} reads the variable whose name is in "name".
      lines_variable="${TOOL_VARIABLE_PREFIX}_LINKS"
      printf -v "$lines_variable" '%s%s\n' "${!lines_variable:-}" "$3$FIELD_SEPARATOR$4$FIELD_SEPARATOR$5"
      ;;
    clone)
      lines_variable="${TOOL_VARIABLE_PREFIX}_CLONES"
      printf -v "$lines_variable" '%s%s\n' "${!lines_variable:-}" "$3$FIELD_SEPARATOR$4"
      ;;
  esac
}

# Finds the hooks and keeps which tools have one. A hook without an entry in
# manifest.yml is a tool of its own.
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
      printf -v "${TOOL_VARIABLE_PREFIX}_PRIORITY" 'high'
    fi
    if ! tool_exists "$tool"; then
      MANIFEST_TOOL_NAMES+="$tool"$'\n'
    fi
  done
}

# Reads manifest.yml and the hooks, if that wasn't done yet. When yq can't read
# the file, MANIFEST_LOADED stays false and nothing is kept.
load_manifest() {
  if [[ $MANIFEST_LOADED == true ]]; then
    return 0
  fi
  local records record kind tool first_field second_field third_field
  records="$(print_manifest_records)" || return 0
  MANIFEST_LOADED=true
  while IFS= read -r record; do
    [[ -n $record ]] || continue
    record="${record//$'\t'/$FIELD_SEPARATOR}"
    IFS="$FIELD_SEPARATOR" read -r kind tool first_field second_field third_field <<<"$record"
    keep_manifest_record "$kind" "$tool" "$first_field" "$second_field" "$third_field"
  done <<<"$records"
  load_hook_names
}

# Forgets everything about the tools and reads it again. For update, when the
# new commits may have changed the files.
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
