# Reads dotyard's .conf files: the manifests (manifests/<tool>.conf) and the
# user's settings (dotyard.conf). docs/manifest.md explains the format.
#
# What each section may contain is in src/config/sections/, one file for each section
# or for a few that belong together. The checks that they share are in
# shared-checks.sh there. A wrong value is a mistake in the file for everything that
# reads it.
#
# To add a section, such as [[fonts]]:
#
#   1. Add its name to one of the two lists of sections below. A section with only a
#      name on each line, or one that can be for one platform, also goes in the list
#      for that.
#   2. Make sections/fonts.sh with the function check_line_of_section_fonts, and add
#      the file to src/modules.list. The function gets the section in brackets, for
#      messages, and reads LINE_KEY and LINE_VALUE. When the line is wrong, it sets
#      LINE_MISTAKE, which is empty before.
#   3. Keep its values. Until then the lines are only checked, and nothing uses them.
#      For a section of dotyard.conf, add a line to the case in load_machine_config,
#      in machine-config.sh. For a section of a manifest, add one to the case in
#      keep_manifest_line, in load-manifest.sh.
#   4. Describe the section in docs/manifest.md.
#   5. Add a test with a wrong value to tests/command-line/read-conf-file.bats, for
#      each new check.
#
# To add a setting, see sections/settings.sh.
#
# scripts/check-manifests loads this file and the ones in sections/ too, on their
# own. So they must not use anything from another file in src/.
#
# A file is only ever read as text. Nothing in it is run.
#
# To go through a file, read the lines that read_conf_file prints:
#
#   conf_lines="$(read_conf_file manifests/fd.conf manifest)" || exit 1
#   while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
#     ...
#   done <<<"$conf_lines"
#
# The functions here give their answers in the variables named in their
# comments, because a $(...) for every line of every file would be slow.

# Goes between the parts of a line that read_conf_file prints, and in other lists
# of lines with parts. Not a tab: "read" would merge the tabs around an empty part.
CONF_SEPARATOR=$'\x1f'

# Every section of a manifest. In dotyard.conf they have the name of a tool in front,
# such as [[fd.package]]. The messages name the sections in this order.
CONF_MANIFEST_SECTIONS="tool"
CONF_MANIFEST_SECTIONS+=" package"
CONF_MANIFEST_SECTIONS+=" command"
CONF_MANIFEST_SECTIONS+=" link"
CONF_MANIFEST_SECTIONS+=" clone"

# Every section that dotyard.conf has of its own.
CONF_SETTINGS_SECTIONS="settings"
CONF_SETTINGS_SECTIONS+=" packages"
CONF_SETTINGS_SECTIONS+=" fonts"
CONF_SETTINGS_SECTIONS+=" repos"
CONF_SETTINGS_SECTIONS+=" required"
CONF_SETTINGS_SECTIONS+=" tools"

# The sections with only a name on each line. All others have "key = value".
# load-manifest.sh and doctor read each of those names as the name of a tool.
CONF_NAME_LIST_SECTIONS="required tools"

# The sections that can be for one platform, such as [[link.mac]].
CONF_PLATFORM_SECTIONS="link"

# Every platform that a file can name.
CONF_PLATFORMS="arch debian fedora linux mac windows"

# True (exit 0) when the space-separated list $1 has the word $2 in it.
list_has_word() {
  local list="$1" word="$2"
  [[ " $list " == *" $word "* && -n $word && $word != *" "* ]]
}

# Removes the spaces and tabs around text $1, and the Windows line ending.
# Sets: TRIMMED_TEXT.
trim_text() {
  TRIMMED_TEXT="$1"
  # The inner part is the leading (then the trailing) spaces; the outer part
  # takes them off.
  TRIMMED_TEXT="${TRIMMED_TEXT#"${TRIMMED_TEXT%%[![:space:]]*}"}"
  TRIMMED_TEXT="${TRIMMED_TEXT%"${TRIMMED_TEXT##*[![:space:]]}"}"
}

# The three bytes that some editors on Windows put at the start of a file. They can't be
# seen, and they are no part of the first line.
CONF_BYTE_ORDER_MARK=$'\xef\xbb\xbf'

# Finds out what line $1 of a file is. Leaves out a byte order mark in front of it. What
# changes a file prints the line itself, so the mark stays in the file.
# Sets: LINE_KIND, one of
#   empty     nothing on it
#   comment   starts with #
#   section   [[name]]; the name is in LINE_SECTION
#   value     key = value; they are in LINE_KEY and LINE_VALUE
#   name      anything else, such as a tool's name in a list; it is in LINE_KEY
#   wrong     a [[section]] with a bracket missing
split_conf_line() {
  local line
  LINE_KIND=wrong LINE_SECTION="" LINE_KEY="" LINE_VALUE=""
  trim_text "${1#"$CONF_BYTE_ORDER_MARK"}"
  line="$TRIMMED_TEXT"
  case "$line" in
    "") LINE_KIND=empty ;;
    "#"*) LINE_KIND=comment ;;
    "[["*"]]")
      line="${line#"[["}"
      trim_text "${line%"]]"}"
      LINE_SECTION="$TRIMMED_TEXT"
      LINE_KIND=section
      ;;
    "["*) ;; # stays wrong
    *" = "*)
      # The first " = " splits the line, so a value can have more of them.
      trim_text "${line%%" = "*}"
      LINE_KEY="$TRIMMED_TEXT"
      trim_text "${line#*" = "}"
      LINE_VALUE="$TRIMMED_TEXT"
      LINE_KIND=value
      ;;
    *)
      LINE_KEY="$line"
      LINE_KIND=name
      ;;
  esac
}

# Splits the name of a section, such as espanso.link.mac, into its parts.
# The parts are taken off the end, because a tool's name can have dots in it
# too: chromium-flags.conf.link.mac is about the tool chromium-flags.conf.
# Argument 1: the kind of file, manifest or settings. Argument 2: the name.
# Sets: SECTION_TOOL (empty when the name has none), SECTION_NAME and
#       SECTION_PLATFORM (empty for every platform).
# Exit code: 1 when that kind of file has no such section.
split_section_name() {
  local file_kind="$1" remaining_name="$2" last_word
  SECTION_TOOL="" SECTION_NAME="" SECTION_PLATFORM=""

  if [[ $file_kind == settings ]] && list_has_word "$CONF_SETTINGS_SECTIONS" "$remaining_name"; then
    SECTION_NAME="$remaining_name"
    return 0
  fi

  last_word="${remaining_name##*.}"
  if [[ $remaining_name == *.* ]] && list_has_word "$CONF_PLATFORMS" "$last_word"; then
    SECTION_PLATFORM="$last_word"
    remaining_name="${remaining_name%.*}"
  fi

  SECTION_NAME="${remaining_name##*.}"
  list_has_word "$CONF_MANIFEST_SECTIONS" "$SECTION_NAME" || return 1
  if [[ -n $SECTION_PLATFORM ]] && ! list_has_word "$CONF_PLATFORM_SECTIONS" "$SECTION_NAME"; then
    return 1
  fi

  # What is left is the tool's name. dotyard.conf needs it; a manifest can't
  # have it, because its file name already says it.
  if [[ $file_kind == manifest ]]; then
    [[ $remaining_name == "$SECTION_NAME" ]]
  else
    SECTION_TOOL="${remaining_name%"$SECTION_NAME"}"
    SECTION_TOOL="${SECTION_TOOL%.}"
    [[ -n $SECTION_TOOL ]]
  fi
}

# True (exit 0) when section $1 is a list of names, one on each line, instead of
# "key = value" lines.
is_name_list() {
  list_has_word "$CONF_NAME_LIST_SECTIONS" "$1"
}

# Prints which sections a kind of file can have, for messages.
# Argument 1: the kind of file, manifest or settings.
print_known_sections() {
  local section sections="$CONF_SETTINGS_SECTIONS"
  local other_sections="a section of a tool's manifest, such as [[fd.package]]"
  if [[ $1 == manifest ]]; then
    sections="$CONF_MANIFEST_SECTIONS"
    other_sections="a link for one platform, such as [[link.mac]]"
  fi
  for section in $sections; do
    printf '[[%s]], ' "$section"
  done
  echo "or $other_sections"
}

# Looks for a mistake in the line that split_conf_line split last, which has a
# value or a name on it. Uses the section that split_section_name split last: the
# function check_line_of_section_<name> checks the key and the value.
# Argument 1: that section in brackets, for the message. Empty when the file has
# had no section yet.
# Sets: LINE_MISTAKE, empty when the line is fine.
find_line_mistake() {
  local section_label="$1"
  # expand_home_folder sets this. Nothing outside this function should see that.
  local FULL_PATH
  LINE_MISTAKE=""
  if [[ -z $section_label ]]; then
    LINE_MISTAKE="$LINE_KEY comes before the first [[section]]"
  elif [[ $LINE_KIND == value ]] || is_name_list "$SECTION_NAME"; then
    run_line_check "check_line_of_section_$SECTION_NAME" "$section_label"
  elif [[ $LINE_KEY == *=* ]]; then
    LINE_MISTAKE="the = in \"$LINE_KEY\" needs a space on both sides, and a value after it"
  else
    LINE_MISTAKE="\"$LINE_KEY\" must be a [[section]], a \"key = value\" or a # comment"
  fi
}

# Runs the function that checks a line. When that function is missing or fails, nobody
# knows whether the line is right, so that counts as a mistake too.
# Argument 1: the function. Argument 2: the section in brackets, which it gets.
# Sets: LINE_MISTAKE when the line is wrong or couldn't be checked.
run_line_check() {
  local check_function="$1" section_label="$2"
  if ! declare -F "$check_function" >/dev/null; then
    LINE_MISTAKE="dotyard can't check this line, because its function $check_function is missing; that is a mistake in dotyard"
  elif ! "$check_function" "$section_label" && [[ -z $LINE_MISTAKE ]]; then
    LINE_MISTAKE="dotyard can't check this line, because its function $check_function failed; that is a mistake in dotyard"
  fi
}

# Checks that a line "key = value" can be in a section of dotyard.conf, so that
# the file can still be read after writing it.
# Argument 1: the section, without brackets. Argument 2: the key. Argument 3:
# the value.
# Sets: LINE_MISTAKE, empty when the line is fine.
# Exit code: 1 when there is a mistake.
check_conf_value() {
  local section="$1" key="$2" value="$3"
  LINE_MISTAKE=""
  # Read the section's line and the new line back: they must give the same text.
  split_conf_line "[[$section]]"
  if [[ $LINE_SECTION != "$section" || $section == *$'\n'* ]] || ! split_section_name settings "$section"; then
    LINE_MISTAKE="unknown section [[$section]]"
    return 1
  fi
  split_conf_line "$key = $value"
  if [[ $LINE_KEY != "$key" || $LINE_VALUE != "$value" || $key$value == *$'\n'* ]]; then
    LINE_MISTAKE="it can't be read back as one \"key = value\" line"
    return 1
  fi
  find_line_mistake "[[$section]]"
  [[ -z $LINE_MISTAKE ]]
}

# Reads a whole file.
# Argument 1: its path. Argument 2: the kind of file, manifest or settings.
# Prints one line for each section and each value, with CONF_SEPARATOR between
# these six parts:
#   line number, tool, section, platform, key, value
# The tool is empty in a manifest and in the sections that dotyard.conf has of its own.
# The platform is empty for every platform. In required and tools, the key is
# the tool's name and the value is empty. Key and value are both empty on the
# line of the section itself, so an empty section can be seen too.
# Sets: CONF_FILE_LINES, the same lines. Using that instead of $(...) saves a
# process, which counts when many files are read.
# Prints every mistake on standard error, as "path:line number: what is wrong".
# Exit code: 1 when there was a mistake. The lines without one are printed,
# except those under a section line with a mistake: they are skipped.
read_conf_file() {
  local path="$1" file_kind="$2"
  local line line_number=0 section_label="" section_is_known=true
  local seen_keys=$'\n' seen_repo_folders=$'\n' mistake exit_code=0
  # expand_home_folder sets this. Nothing outside this function should see that.
  local FULL_PATH
  CONF_FILE_LINES=""
  if [[ ! -f $path || ! -r $path ]]; then
    echo "$path: can't be read" >&2
    return 1
  fi

  # The || part reads a last line that has no line break after it.
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    mistake=""
    split_conf_line "$line"
    case "$LINE_KIND" in
      section)
        section_label="[[$LINE_SECTION]]"
        if split_section_name "$file_kind" "$LINE_SECTION"; then
          section_is_known=true
          add_conf_line "$line_number" "" ""
        else
          section_is_known=false
          mistake="unknown section $section_label (use $(print_known_sections "$file_kind"))"
        fi
        ;;
      value | name)
        if [[ $section_is_known == false ]]; then
          continue # the section's own line was reported already
        fi
        find_line_mistake "$section_label"
        if [[ -z $LINE_MISTAKE && $seen_keys == *$'\n'"$section_label $LINE_KEY"$'\n'* ]]; then
          LINE_MISTAKE="$LINE_KEY is in $section_label twice; keep one of them"
        fi
        # Two repos can't be in one folder.
        if [[ -z $LINE_MISTAKE && $SECTION_NAME == repos ]]; then
          expand_home_folder "$LINE_VALUE"
          if [[ $seen_repo_folders == *$'\n'"$FULL_PATH"$'\n'* ]]; then
            LINE_MISTAKE="$LINE_VALUE is in $section_label twice; give each repo its own folder"
          fi
          seen_repo_folders+="$FULL_PATH"$'\n'
        fi
        mistake="$LINE_MISTAKE"
        if [[ -z $mistake ]]; then
          seen_keys+="$section_label $LINE_KEY"$'\n'
          add_conf_line "$line_number" "$LINE_KEY" "$LINE_VALUE"
        fi
        ;;
      wrong)
        # The lines after it belong to a section nobody can name, not to the
        # one before it, so they are skipped.
        section_is_known=false
        mistake="a [[section]] needs two brackets on both sides"
        ;;
    esac
    if [[ -n $mistake ]]; then
      echo "$path:$line_number: $mistake" >&2
      exit_code=1
    fi
  done <"$path"
  printf '%s' "$CONF_FILE_LINES"
  return "$exit_code"
}

# Adds a line to CONF_FILE_LINES, for the section in the SECTION_ variables.
# Argument 1: the line number. Argument 2: the key. Argument 3: the value.
add_conf_line() {
  local separator="$CONF_SEPARATOR"
  CONF_FILE_LINES+="$1$separator$SECTION_TOOL$separator$SECTION_NAME$separator$SECTION_PLATFORM$separator$2$separator$3"$'\n'
}

# Follows a link, and a link to a link, to the real file.
# Argument 1: the path of a file that exists, or of a link to one.
# Sets: REAL_FILE_PATH, which is the same path when it isn't a link.
# Exit code: 1 when a link can't be read.
find_real_file() {
  local link_target
  REAL_FILE_PATH="$1"
  # One link at a time: older versions of macOS have no "readlink -f".
  while [[ -L $REAL_FILE_PATH ]]; do
    link_target="$(readlink "$REAL_FILE_PATH")" || return 1
    case "$link_target" in
      /*) REAL_FILE_PATH="$link_target" ;;
      # Any other target starts in the folder that the link is in.
      *) REAL_FILE_PATH="$(dirname "$REAL_FILE_PATH")/$link_target" ;;
    esac
  done
}

# Replaces a file by what a command prints. The new text goes into a temporary
# file next to the old one first, so a failure halfway leaves the old one as
# it was. The file keeps its permissions, and a link stays a link: the file it
# leads to is replaced.
# Argument 1: the file, which must exist. The rest: the command.
# Exit code: 1, with the file unchanged, when the command fails or the file
# can't be written. A read-only file can't be written either.
replace_conf_file() {
  local path="$1" temporary_file
  shift
  find_real_file "$path" || return 1
  # mktemp picks a name that no other file has.
  temporary_file="$(mktemp "$REAL_FILE_PATH.XXXXXX")" || return 1
  # cp -p is here for the permissions. The command's text then replaces the
  # copied text, and mv puts the finished file in place in one step.
  if ! cp -p "$REAL_FILE_PATH" "$temporary_file" ||
    ! "$@" >"$temporary_file" ||
    ! mv -f "$temporary_file" "$REAL_FILE_PATH"; then
    rm -f "$temporary_file"
    echo "$path: can't be written" >&2
    return 1
  fi
}

# Changes one value in dotyard.conf and keeps every other line as it is,
# comments too. A key that isn't there yet is added under its section, and a section
# that isn't there at the end of the file. Changes the file even in a dry run:
# the caller has to check for that.
# Argument 1: the file, which must exist. Argument 2: the section, as in the
# file but without brackets. Argument 3: the key. Argument 4: the new value.
# Exit code: 1, with the file unchanged, when the file has a mistake in it
# (every mistake is printed on standard error), the new line would be a mistake
# itself or the file can't be written.
set_conf_value() {
  local path="$1" section="$2" key="$3" value="$4"
  local line line_number=0 current_section="" section_line=0 key_line=0

  # With a mistake in the file, such as a missing bracket, it isn't sure which
  # section a line belongs to. The user has to correct it first.
  read_conf_file "$path" settings >/dev/null || return 1

  if ! check_conf_value "$section" "$key" "$value"; then
    echo "$path: can't write $key = $value: $LINE_MISTAKE" >&2
    return 1
  fi

  # Find the line to replace, or the section to add it under.
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    split_conf_line "$line"
    if [[ $LINE_KIND == section ]]; then
      current_section="$LINE_SECTION"
      if [[ $current_section == "$section" && $section_line -eq 0 ]]; then
        section_line=$line_number
      fi
    elif [[ $LINE_KIND == value && $current_section == "$section" && $LINE_KEY == "$key" ]]; then
      key_line=$line_number
    fi
  done <"$path" || return 1

  replace_conf_file "$path" \
    print_file_with_value "$path" "$key_line" "$section_line" "$section" "$key = $value"
}

# Prints a file with one line changed or added, for set_conf_value.
# Argument 1: the file. Argument 2: the number of the line to replace, or 0.
# Argument 3: the number of the section's line, or 0. Argument 4: the section.
# Argument 5: the new line.
# Exit code: 1 when the file can't be read or printing fails, for example on a
# full disk.
print_file_with_value() {
  local path="$1" key_line="$2" section_line="$3" section="$4" new_line="$5"
  local line line_number=0
  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    if [[ $line_number -eq $key_line ]]; then
      line="$new_line"
    elif [[ $key_line -eq 0 && $line_number -eq $section_line ]]; then
      line+=$'\n'"$new_line"
    fi
    printf '%s\n' "$line" || return 1
  done <"$path" || return 1
  if [[ $key_line -eq 0 && $section_line -eq 0 ]]; then
    printf '\n[[%s]]\n%s\n' "$section" "$new_line" || return 1
  fi
}

# Replaces all the names in the required or tools section of dotyard.conf. They
# are written one on each line, in alphabetical order. Every other line stays:
# comments directly under the section's own line stay above the names, and
# other comments in the section end up below them. A section that isn't there
# is added at the end. Changes the file even in a dry run: the caller has to
# check for that.
# Argument 1: the file, which must exist. Argument 2: required or tools.
# Argument 3: the names, one on each line, in any order. Empty for no names.
# Exit code: 1, with the file unchanged, when the file has a mistake in it
# (every mistake is printed on standard error), the section isn't a list, a name
# can't be in the file or the file can't be written.
set_conf_names() {
  local path="$1" section="$2" names="$3" name sorted_names=""

  if ! is_name_list "$section"; then
    echo "$path: [[$section]] isn't a list of names" >&2
    return 1
  fi

  # With a mistake in the file, such as a missing bracket, lines of another
  # section would look like old names and be deleted.
  read_conf_file "$path" settings >/dev/null || return 1

  while IFS= read -r name; do
    split_conf_line "$name"
    if [[ $LINE_KIND == empty ]]; then
      continue
    fi
    if [[ $LINE_KIND != name || $name == *[[:space:]]* ]]; then
      echo "$path: can't write the name $name" >&2
      return 1
    fi
    sorted_names+="$name"$'\n'
  done <<<"$names"
  # LC_ALL=C: the same order on every machine. When sort fails, its answer is
  # empty, and writing that would delete every name.
  sorted_names="$(printf '%s' "$sorted_names" | LC_ALL=C sort -u)" || return 1
  replace_conf_file "$path" print_file_with_names "$path" "$section" "$sorted_names"
}

# Prints a file with other names in one section, for set_conf_names.
# Argument 1: the file. Argument 2: the section. Argument 3: the names, sorted.
# Exit code: 1 when the file can't be read or printing fails.
print_file_with_names() {
  local path="$1" section="$2" names="$3" line names_are_printed=false
  # Where the line is: outside the section, at its top (its own line and the
  # comments directly under it), or in the rest of it.
  local place=outside
  # A line break after the last name, but no empty line when there are none.
  names="${names:+$names$'\n'}"
  while IFS= read -r line || [[ -n $line ]]; do
    split_conf_line "$line"
    if [[ $place == top && $LINE_KIND != comment ]]; then
      printf '%s' "$names" || return 1
      names_are_printed=true
      place=rest
    fi
    if [[ $LINE_KIND == section ]]; then
      place=outside
      if [[ $LINE_SECTION == "$section" ]]; then
        # A second section with the same name only loses its names.
        place=rest
        if [[ $names_are_printed == false ]]; then
          place=top
        fi
      fi
    elif [[ $place == rest && $LINE_KIND == name ]]; then
      continue # an old name
    fi
    printf '%s\n' "$line" || return 1
  done <"$path" || return 1

  if [[ $place == top ]]; then
    printf '%s' "$names" || return 1
  elif [[ $names_are_printed == false ]]; then
    printf '\n[[%s]]\n%s' "$section" "$names" || return 1
  fi
}

# Removes one section from dotyard.conf: its own line, its values, and the empty
# line above it. Comments in it stay, because only the user writes those. Changes
# the file even in a dry run: the caller has to check for that.
# Argument 1: the file, which must exist. Argument 2: the section, as in the
# file but without brackets.
# Exit code: 1, with the file unchanged, when the file has a mistake in it
# (every mistake is printed on standard error) or can't be written.
remove_conf_section() {
  local path="$1" section="$2"
  read_conf_file "$path" settings >/dev/null || return 1
  replace_conf_file "$path" print_file_without_section "$path" "$section"
}

# Prints a file without one section, for remove_conf_section.
# Argument 1: the file. Argument 2: the section.
# Exit code: 1 when the file can't be read or printing fails.
print_file_without_section() {
  local path="$1" section="$2" line is_in_section=false
  # An empty line is only printed together with the line after it. So the one
  # above the section can be left out.
  local waiting_empty_line=""
  while IFS= read -r line || [[ -n $line ]]; do
    split_conf_line "$line"
    if [[ $LINE_KIND == section ]]; then
      is_in_section=false
      if [[ $LINE_SECTION == "$section" ]]; then
        is_in_section=true
        waiting_empty_line=""
        continue
      fi
    elif [[ $is_in_section == true && ($LINE_KIND == value || $LINE_KIND == name) ]]; then
      continue
    fi
    printf '%s' "$waiting_empty_line" || return 1
    waiting_empty_line=""
    if [[ $LINE_KIND == empty ]]; then
      waiting_empty_line=$'\n'
      continue
    fi
    printf '%s\n' "$line" || return 1
  done <"$path" || return 1
  printf '%s' "$waiting_empty_line"
}
