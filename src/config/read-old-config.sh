# Reads an old config.yml, for the first dotyard.conf.
#
# Both the old dotfiles script and older versions of dotyard had one. It is YAML,
# but always in this simple shape, so it needs no real YAML reader:
#
#   settings:
#     shell: zsh          # a comment
#   required: [git, zsh]
#   tools:
#     - bat
#
# A line that is anything else is skipped, such as a list in brackets that goes on
# over several lines. The user sees its text, to add it to dotyard.conf by hand.

# What was read: lines of "required", "tools" or "setting", a name, and for a
# setting its value, with tabs between.
OLD_CONFIG_RECORDS=""

# The part of the file that the next lines belong to: settings, required, tools,
# or nothing.
OLD_CONFIG_SECTION=""

# Set by set_old_config_value.
OLD_CONFIG_VALUE=""

# Reads an old config.yml into OLD_CONFIG_RECORDS. The file is only read.
#   $1: the file
read_old_config_file() {
  local path="$1" line line_number=0
  OLD_CONFIG_RECORDS=""
  OLD_CONFIG_SECTION=""
  # The || part reads a last line that has no line break after it.
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    if ! read_old_config_line "$line"; then
      trim_text "$line"
      log warn "$(shorten_home_path "$path"): don't understand line $line_number, so skipped it: $TRIMMED_TEXT (add what it says to dotyard.conf yourself)"
    fi
  done <"$path"
}

# Reads one line, and adds what it says to OLD_CONFIG_RECORDS.
#   $1: the line
# Exit code: 1 when it isn't a line of the simple shape. Nothing is added then.
read_old_config_line() {
  local full_line="$1" line name value
  # In a variable, because Bash versions disagree on quotes after =~.
  local name_and_value_pattern='^([A-Za-z0-9_]+):([[:space:]].*)?$'
  trim_text "$full_line"
  line="$TRIMMED_TEXT"
  case "$line" in
    "" | "#"* | "---") return 0 ;;
    "- "*)
      # One tool of a list. A comma has no meaning here, only between brackets.
      if [[ $OLD_CONFIG_SECTION != required && $OLD_CONFIG_SECTION != tools ]]; then
        return 1
      fi
      add_old_config_tool "${line#-}"
      return
      ;;
  esac

  if [[ ! $line =~ $name_and_value_pattern ]]; then
    return 1
  fi
  name="${BASH_REMATCH[1]}"
  value="${BASH_REMATCH[2]:-}"

  # A line that starts with a space is a setting.
  if [[ $full_line == [[:space:]]* ]]; then
    if [[ $OLD_CONFIG_SECTION != settings ]]; then
      return 1
    fi
    set_old_config_value "$value" || return 1
    if [[ -n $OLD_CONFIG_VALUE ]]; then
      OLD_CONFIG_RECORDS+="setting"$'\t'"$name"$'\t'"$OLD_CONFIG_VALUE"$'\n'
    fi
    return 0
  fi

  OLD_CONFIG_SECTION="$name"
  case "$name" in
    settings)
      # The settings are on the lines after this one.
      set_old_config_value "$value" && [[ -z $OLD_CONFIG_VALUE ]]
      ;;
    required | tools) read_old_config_list "$value" ;;
    *) return 1 ;;
  esac
}

# Reads what comes after "required:" or "tools:". That is nothing when the tools
# are on the next lines, or else all of them in brackets: [git, zsh].
#   $1: the text after the colon
# Exit code: 1 when it is anything else. Nothing is added then.
read_old_config_list() {
  local list listed_name records_before="$OLD_CONFIG_RECORDS"
  local -a listed_names=()
  # A comment after the list.
  trim_text "${1%%[[:space:]]#*}"
  list="$TRIMMED_TEXT"
  case "$list" in
    "" | "[]") return 0 ;;
    "["*"]") ;;
    *) return 1 ;;
  esac
  list="${list#"["}"
  IFS=, read -r -a listed_names <<<"${list%"]"}"
  for listed_name in ${listed_names[@]+"${listed_names[@]}"}; do
    if ! add_old_config_tool "$listed_name"; then
      # The user is told that the whole line was skipped, so that has to be true.
      OLD_CONFIG_RECORDS="$records_before"
      return 1
    fi
  done
}

# Adds one tool to OLD_CONFIG_RECORDS, in the list that OLD_CONFIG_SECTION names.
#   $1: the tool, as it is in the file
# Exit code: 1 when it isn't a plain name. Nothing is added then.
add_old_config_tool() {
  set_old_config_value "$1" || return 1
  if [[ -z $OLD_CONFIG_VALUE || $OLD_CONFIG_VALUE == *[[:space:]:]* ]]; then
    return 1
  fi
  OLD_CONFIG_RECORDS+="$OLD_CONFIG_SECTION"$'\t'"$OLD_CONFIG_VALUE"$'\n'
}

# Takes the quotes and the comment off a value, and puts it in OLD_CONFIG_VALUE.
# That is empty when there is no value.
#   $1: the text in the file
# Exit code: 1 when it is more than plain text or text in quotes.
set_old_config_value() {
  local text quote
  OLD_CONFIG_VALUE=""
  trim_text "$1"
  text="$TRIMMED_TEXT"
  case "$text" in
    "" | "#"*) return 0 ;;
    '"'* | "'"*)
      quote="${text:0:1}"
      text="${text:1}"
      # A \ between double quotes changes the character after it.
      if [[ $text != *"$quote"* || ($quote == '"' && $text == *\\*) ]]; then
        return 1
      fi
      OLD_CONFIG_VALUE="${text%%"$quote"*}"
      # Only a comment can come after the second quote.
      trim_text "${text#*"$quote"}"
      [[ -z $TRIMMED_TEXT || $TRIMMED_TEXT == "#"* ]]
      return
      ;;
    # These start something special in YAML, such as a list or a long text.
    "["* | "]"* | "{"* | "}"* | "|"* | ">"* | "&"* | "*"* | "!"* | "%"* | "@"* | '`'*) return 1 ;;
  esac
  trim_text "${text%%[[:space:]]#*}"
  # Both of these mean "no value" in YAML.
  if [[ $TRIMMED_TEXT != "~" && $TRIMMED_TEXT != null ]]; then
    OLD_CONFIG_VALUE="$TRIMMED_TEXT"
  fi
}
