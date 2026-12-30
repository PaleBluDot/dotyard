# Reads dotyard.conf, the file that says what this machine uses.
#
# It holds the tools of this machine, which of them are required, packages that
# aren't a tool, and the settings. write-machine-config.sh changes the file. Its sections that change
# the manifest of a tool aren't used here.
#
# A setting is kept in a variable SETTING_<name>, with an = sign in front of the
# value to tell an empty value from none.

# true once dotyard.conf has been read, or when there is nothing to read.
MACHINE_CONFIG_LOADED=false

# What is wrong in dotyard.conf, one mistake per line, such as
# "dotyard.conf:3: unknown key colour in [[settings]]". Empty when nothing is.
MACHINE_CONFIG_MISTAKES=""

# The names in the two lists of dotyard.conf, one per line, each ending in a
# newline. REQUIRED_TOOL_NAMES is [[required]], OTHER_TOOL_NAMES is [[tools]].
REQUIRED_TOOL_NAMES=""
OTHER_TOOL_NAMES=""

# The packages in [[packages]], one per line: the package manager, a space, and the
# name of the package. Each line ends in a newline.
EXTRA_PACKAGES=""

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
  REQUIRED_TOOL_NAMES=""
  OTHER_TOOL_NAMES=""
  EXTRA_PACKAGES=""
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    # -e is false for a link to nothing, so that needs -L.
    if [[ -e $DOTYARD_CONFIG ]]; then
      MACHINE_CONFIG_MISTAKES="dotyard.conf isn't a file"
    elif [[ -L $DOTYARD_CONFIG ]]; then
      MACHINE_CONFIG_MISTAKES="dotyard.conf is a broken link: the file it links to is gone"
    fi
    return 0
  fi

  # The file is read twice: read_conf_file prints the mistakes and the good lines
  # in two different places, and a variable can hold only one of them. This time
  # only the mistakes: those are on standard error.
  MACHINE_CONFIG_MISTAKES="$(read_conf_file "$DOTYARD_CONFIG" settings 2>&1 >/dev/null)" || true
  MACHINE_CONFIG_MISTAKES="${MACHINE_CONFIG_MISTAKES//"$DOTYARD_CONFIG"/dotyard.conf}"

  # The second time only the lines without one. The _ parts aren't needed here.
  local section key value
  while IFS="$CONF_SEPARATOR" read -r _ _ section _ key value; do
    # The line of the [[section]] itself has no key.
    [[ -n $key ]] || continue
    case "$section" in
      settings) keep_setting "$key" "$value" ;;
      required) REQUIRED_TOOL_NAMES+="$key"$'\n' ;;
      tools) OTHER_TOOL_NAMES+="$key"$'\n' ;;
      packages) keep_extra_packages "$key" "$value" ;;
    esac
  done < <(read_conf_file "$DOTYARD_CONFIG" settings 2>/dev/null || true)
}

# Adds one line of [[packages]] to EXTRA_PACKAGES.
#   $1: the package manager
#   $2: the packages, with spaces between
keep_extra_packages() {
  local manager="$1" package
  # Not quoted on purpose: one word for each package. read_conf_file has checked
  # that the names have no * or other odd characters.
  for package in $2; do
    EXTRA_PACKAGES+="$manager $package"$'\n'
  done
}

# Shows every mistake in dotyard.conf as an error. Only for when there is one.
show_config_mistakes() {
  local mistake
  while IFS= read -r mistake; do
    log error "$mistake"
  done <<<"$MACHINE_CONFIG_MISTAKES"
}

# Warns when dotyard.conf has a mistake in it. For commands that only show
# something: they go on with the lines that are fine.
warn_about_config_mistakes() {
  if [[ -z $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    # A broken link, or a folder.
    log warn "$MACHINE_CONFIG_MISTAKES; so nothing in it is used here"
  else
    log warn "dotyard.conf has mistakes in it, so this can be incomplete; run: dotyard doctor"
  fi
}

# Reads dotyard.conf once more, because the user can have changed it during this
# run. When it is gone, what was read before still counts.
# Exit code: 1 when it has a mistake in it now, after showing them all. The lists
# stay as they were then: a required tool on a line that can't be read has to stay
# required for the rest of the run.
read_machine_config_again() {
  local earlier_required_tools="$REQUIRED_TOOL_NAMES" earlier_other_tools="$OTHER_TOOL_NAMES"
  if [[ ! -e $DOTYARD_CONFIG && ! -L $DOTYARD_CONFIG ]]; then
    return 0
  fi
  MACHINE_CONFIG_LOADED=false
  load_machine_config
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    REQUIRED_TOOL_NAMES="$earlier_required_tools"
    OTHER_TOOL_NAMES="$earlier_other_tools"
    show_config_mistakes
    return 1
  fi
}

# Stops the run with exit code 1 when dotyard.conf has a mistake in it, and shows
# them all. For commands that change something: a required tool on a line that
# can't be read would otherwise be removed.
stop_at_config_mistakes() {
  if [[ -z $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  show_config_mistakes
  log error "nothing changed; correct $(shorten_home_path "$DOTYARD_CONFIG") first"
  exit 1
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
# per line, in the order of manifest.yml.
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
# keep the order of manifest.yml.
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
