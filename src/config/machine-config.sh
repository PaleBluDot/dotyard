# Reads dotyard.conf, the file that says what this machine uses.
#
# It holds the tools of this machine, which of them are required, packages that
# aren't a tool, fonts, the user's own repos, and the settings. write-machine-config.sh changes the file. Its
# sections that change the manifest of a tool are used in load-manifest.sh.
#
# A setting is kept in a variable SETTING_<name>, with an = sign in front of the
# value to tell an empty value from none.

# true once dotyard.conf has been read, or when there is nothing to read.
MACHINE_CONFIG_LOADED=false

# What is wrong in dotyard.conf, one mistake per line, in the form of
# print_config_mistakes. Empty when nothing is.
MACHINE_CONFIG_MISTAKES=""

# The lines of dotyard.conf without a mistake, as read_conf_file prints them.
MACHINE_CONFIG_LINES=""

# The names in the two lists of dotyard.conf, one per line, each ending in a
# newline. REQUIRED_TOOL_NAMES is [[required]], OTHER_TOOL_NAMES is [[tools]].
REQUIRED_TOOL_NAMES=""
OTHER_TOOL_NAMES=""

# The lines in [[packages]]: the package manager, a space, and its packages with
# spaces between. Each line ends in a newline.
EXTRA_PACKAGES=""

# The names in [[fonts]], with spaces between.
WANTED_NERD_FONTS=""

# The lines in [[repos]]: the repo, CONF_SEPARATOR and its destination. Each line ends
# in a newline.
OWN_REPOS=""

# Reads dotyard.conf, if that wasn't done yet. When nothing is there, that is the
# same as an empty file. A broken link or a folder in its place is a mistake: what
# is required on this machine isn't known then. The lines without a mistake count,
# also when others have one.
load_machine_config() {
  if [[ $MACHINE_CONFIG_LOADED == true ]]; then
    return 0
  fi
  MACHINE_CONFIG_LOADED=true
  MACHINE_CONFIG_MISTAKES=""
  MACHINE_CONFIG_LINES=""
  REQUIRED_TOOL_NAMES=""
  OTHER_TOOL_NAMES=""
  EXTRA_PACKAGES=""
  WANTED_NERD_FONTS=""
  OWN_REPOS=""
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    # -e is false for a link to nothing, so that needs -L.
    if [[ -e $DOTYARD_CONFIG ]]; then
      MACHINE_CONFIG_MISTAKES="dotyard.conf isn't a file"
    elif [[ -L $DOTYARD_CONFIG ]]; then
      MACHINE_CONFIG_MISTAKES="dotyard.conf is a broken link: the file it links to is gone"
    fi
    return 0
  fi

  # read_conf_file prints the good lines and the mistakes in two different places,
  # and a variable can hold only one of them. So a file with a mistake in it is
  # read a second time, for only the mistakes.
  if ! MACHINE_CONFIG_LINES="$(read_conf_file "$DOTYARD_CONFIG" settings 2>/dev/null)"; then
    MACHINE_CONFIG_MISTAKES="$(print_config_mistakes)"
  fi

  # The _ parts aren't needed here.
  local section key value
  while IFS="$CONF_SEPARATOR" read -r _ _ section _ key value; do
    # The line of the [[section]] itself has no key.
    [[ -n $key ]] || continue
    case "$section" in
      settings) keep_setting "$key" "$value" ;;
      required) REQUIRED_TOOL_NAMES+="$key"$'\n' ;;
      tools) OTHER_TOOL_NAMES+="$key"$'\n' ;;
      packages) EXTRA_PACKAGES+="$key $value"$'\n' ;;
      # nerd is the only key that it can have.
      fonts) WANTED_NERD_FONTS="$value" ;;
      repos) OWN_REPOS+="$key$CONF_SEPARATOR$value"$'\n' ;;
    esac
  done <<<"$MACHINE_CONFIG_LINES"
}

# Prints every mistake in dotyard.conf, one per line: the file, the line number, the
# line itself, and what is wrong with it. Only for a file that is there.
print_config_mistakes() {
  local mistake line_number shown_config_file
  shown_config_file="$(shorten_home_path "$DOTYARD_CONFIG")"
  while IFS= read -r mistake; do
    # It starts with the file. After that come the line number and what is wrong.
    mistake="${mistake#"$DOTYARD_CONFIG:"}"
    line_number="${mistake%%:*}"
    if [[ $line_number =~ ^[0-9]+$ ]]; then
      print_config_line_mistake "$line_number" "${mistake#*: }"
    elif [[ -n $mistake ]]; then
      # About the whole file.
      printf '%s:%s\n' "$shown_config_file" "$mistake"
    fi
  done <<<"$(read_conf_file "$DOTYARD_CONFIG" settings 2>&1 >/dev/null || true)"
}

# Prints one mistake in the form of print_config_mistakes. A mistyped address of a repo
# can have a password in it, so everything before an @ is left out of the line, and out of
# what is wrong with it.
#   $1: the line number
#   $2: what is wrong
print_config_line_mistake() {
  local line explanation="$2" line_part text_before_at
  local -a line_words
  # split_conf_line sets these. Nothing outside this function should see that.
  local TRIMMED_TEXT LINE_KIND LINE_SECTION LINE_KEY LINE_VALUE
  trim_text "$(sed -n "$1p" "$DOTYARD_CONFIG")"
  line="$TRIMMED_TEXT"
  split_conf_line "$line"
  if [[ $line == *@* ]]; then
    # The explanation can name the whole line, the section, one side of
    # the = or one word of it.
    read -r -a line_words <<<"$line"
    for line_part in "$line" "$LINE_SECTION" "$LINE_KEY" "$LINE_VALUE" "${line_words[@]}"; do
      text_before_at="${line_part%@*}"
      # git is the usual name in an SSH address, and explanations have it in an example.
      if [[ $line_part == *@* && -n $text_before_at && $text_before_at != git ]]; then
        explanation="${explanation//"$text_before_at@"/***@}"
      fi
    done
    line="***@${line##*@}"
  fi
  printf '%s:%s: "%s": %s\n' "$(shorten_home_path "$DOTYARD_CONFIG")" "$1" "$line" "$explanation"
}

# Says that dotyard.conf has a mistake in it. Only doctor shows which one.
show_config_error() {
  log error "dotyard.conf has an error, so it wasn't loaded and nothing was changed; run dotyard doctor to see what is wrong"
}

# Reads dotyard.conf once more, because the user can have changed it during this
# run. When it is gone, what was read before still counts.
# Exit code: 1 when it has a mistake in it now, after saying so. What was read
# before stays then: a required tool on a line that can't be read has to stay
# required for the rest of the run.
read_machine_config_again() {
  local earlier_required_tools="$REQUIRED_TOOL_NAMES" earlier_other_tools="$OTHER_TOOL_NAMES"
  local earlier_lines="$MACHINE_CONFIG_LINES" earlier_extra_packages="$EXTRA_PACKAGES"
  local earlier_fonts="$WANTED_NERD_FONTS" earlier_own_repos="$OWN_REPOS"
  if [[ ! -e $DOTYARD_CONFIG && ! -L $DOTYARD_CONFIG ]]; then
    return 0
  fi
  MACHINE_CONFIG_LOADED=false
  load_machine_config
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    REQUIRED_TOOL_NAMES="$earlier_required_tools"
    OTHER_TOOL_NAMES="$earlier_other_tools"
    MACHINE_CONFIG_LINES="$earlier_lines"
    EXTRA_PACKAGES="$earlier_extra_packages"
    WANTED_NERD_FONTS="$earlier_fonts"
    OWN_REPOS="$earlier_own_repos"
    log error "dotyard.conf has an error in it now, so it isn't used or changed; run dotyard doctor to see what is wrong"
    return 1
  fi
}

# Stops the run with exit code 1 when dotyard.conf has a mistake in it. main calls
# this before every command that uses the settings: a required tool on a line that
# can't be read would otherwise be removed.
stop_at_config_mistakes() {
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    show_config_error
    exit 1
  fi
}

# Keeps a setting for the rest of this run. A name that can't be part of a
# variable name is no setting of dotyard, so it is left out.
#   $1: the name
#   $2: the value
keep_setting() {
  if [[ $1 =~ ^[A-Za-z0-9_]+$ ]]; then
    printf -v "SETTING_$1" '=%s' "$2"
  fi
}

# Prints the value of a setting. Nothing when it isn't set.
#   $1: the name
print_setting() {
  load_machine_config
  local variable_name="SETTING_$1" value
  value="${!variable_name:-}"
  echo "${value#=}"
}

# Says whether a tool is required on this machine. Those are never removed
# without --force.
#   $1: the tool
tool_is_required() {
  load_machine_config
  is_line_in_list "$1" "$REQUIRED_TOOL_NAMES"
}

# Says whether a tool is in one of the two lists of dotyard.conf.
#   $1: the tool
tool_is_in_config() {
  load_machine_config
  is_line_in_list "$1" "$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
}

# Prints the list of dotyard.conf a tool is in: required, tools, or - for none.
#   $1: the tool
print_config_list_of_tool() {
  if tool_is_required "$1"; then
    echo required
  elif tool_is_in_config "$1"; then
    echo tools
  else
    echo -
  fi
}

# Prints the tools in dotyard.conf that exist and are used on this platform, one
# per line, in alphabetical order.
list_config_tools() {
  local tool
  while IFS= read -r tool; do
    if tool_is_in_config "$tool" && tool_is_used_here "$tool"; then
      echo "$tool"
    fi
  done < <(list_manifest_tools)
}

# Prints the group a tool belongs to. The groups are handled in this order:
# high (priority: high), required (on this machine), and rest.
#   $1: the tool
print_run_order_group() {
  if tool_has_high_priority "$1"; then
    echo high
  elif tool_is_required "$1"; then
    echo required
  else
    echo rest
  fi
}

# Prints tools in the order they are handled, one per line. Within a group they
# keep the order of the alphabet.
#   $@: the tools
sort_tools_in_run_order() {
  local wanted_tools tool group
  wanted_tools="$(printf '%s\n' "$@")"
  for group in high required rest; do
    while IFS= read -r tool; do
      if is_line_in_list "$tool" "$wanted_tools" && [[ $(print_run_order_group "$tool") == "$group" ]]; then
        echo "$tool"
      fi
    done <<<"$MANIFEST_TOOL_NAMES"
  done
}
