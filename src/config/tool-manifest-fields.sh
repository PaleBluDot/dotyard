# One tool's fields from manifest.yml, for this platform.
#
# Its package, its command, where its links go and what kind of link each one
# is, and the git repos it needs cloned.
#
# The functions that start with "set" put their answer in a variable instead of
# printing it. They are for the lists of all tools: $(...) starts a new process
# every time, and that adds up.

TOOL_PACKAGE=""             # set by set_tool_package
TOOL_COMMAND=""             # set by set_tool_command
NORMALIZED_DESTINATION=""   # set by set_normalized_destination

# What kind of link it is, true or false. Set by set_link_kind.
LINK_IS_COPY=false           # a copy owned by root, outside the home folder
LINK_HAS_SECRETS=false       # a file filled in from 1Password
LINK_IS_SYSTEMD_UNIT=false   # a copied systemd unit that has to be turned on

# ─── Package and command ────────────────────────────────────────────────

# Prints the package of a tool on this platform. Several packages are separated
# by spaces. Nothing when there is nothing to install here.
#   $1: the tool
print_tool_package() {
  set_tool_package "$1"
  echo "$TOOL_PACKAGE"
}

# Puts the same in TOOL_PACKAGE.
#   $1: the tool
set_tool_package() {
  load_manifest
  set_tool_variable_prefix "$1"
  TOOL_PACKAGE=""
  if set_platform_value "${TOOL_VARIABLE_PREFIX}_PACKAGE"; then
    TOOL_PACKAGE="$PLATFORM_VALUE"
  fi
}

# Prints the command that shows a tool is installed: command: in manifest.yml,
# or else the name of the tool.
#   $1: the tool
print_tool_command() {
  set_tool_command "$1"
  echo "$TOOL_COMMAND"
}

# Puts the same in TOOL_COMMAND.
#   $1: the tool
set_tool_command() {
  load_manifest
  set_tool_variable_prefix "$1"
  TOOL_COMMAND="$1"
  if set_platform_value "${TOOL_VARIABLE_PREFIX}_COMMAND" && [[ -n $PLATFORM_VALUE ]]; then
    TOOL_COMMAND="$PLATFORM_VALUE"
  fi
}

# ─── Links and clones ───────────────────────────────────────────────────

# Takes $HOME/ or ~/ off the start of a destination from manifest.yml, and puts
# the rest in NORMALIZED_DESTINATION. Another full path stays as it is: that is
# a system file.
#   $1: the destination
set_normalized_destination() {
  NORMALIZED_DESTINATION="$1"
  case "$1" in
    # In single quotes, because manifest.yml has these characters literally.
    '$HOME/'*) NORMALIZED_DESTINATION="${1#\$HOME/}" ;;
    '${HOME}/'*) NORMALIZED_DESTINATION="${1#\$\{HOME\}/}" ;;
    '~/'*) NORMALIZED_DESTINATION="${1#\~/}" ;;
    "$HOME/"*) NORMALIZED_DESTINATION="${1#"$HOME"/}" ;;
  esac
}

# Prints the links of a tool, one per line: the source, a tab, and the
# destination. The source is a path in config/. The destination is a path in the
# home folder, or a full path for a system file. Prints nothing for a tool that
# isn't used here, and leaves out links that aren't for this platform.
#   $1: the tool
list_tool_links() {
  if ! tool_is_used_here "$1"; then
    return 0
  fi
  set_tool_variable_prefix "$1"
  local links_variable="${TOOL_VARIABLE_PREFIX}_LINKS"
  local source platform destination
  # A source can have one destination for each platform, on lines that follow
  # each other. Remember the best one until the next source starts.
  local current_source="" best_destination="" best_rank=0
  while IFS="$FIELD_SEPARATOR" read -r source platform destination; do
    [[ -n $source ]] || continue
    if [[ $source != "$current_source" ]]; then
      print_link_line "$current_source" "$best_destination"
      current_source="$source"
      best_destination=""
      best_rank=0
    fi
    set_platform_rank "$platform"
    if [[ $PLATFORM_RANK -gt $best_rank ]]; then
      best_destination="$destination"
      best_rank=$PLATFORM_RANK
    fi
  done <<<"${!links_variable:-}"
  print_link_line "$current_source" "$best_destination"
}

# Prints one line for list_tool_links. Nothing when there is no destination.
#   $1: the source
#   $2: the destination, as in manifest.yml
print_link_line() {
  if [[ -n $1 && -n $2 ]]; then
    set_normalized_destination "$2"
    printf '%s\t%s\n' "$1" "$NORMALIZED_DESTINATION"
  fi
}

# Prints the git repos a tool needs, one per line: the URL, a tab, and the
# destination in the home folder. Nothing for a tool that isn't used here.
#   $1: the tool
list_tool_clones() {
  if ! tool_is_used_here "$1"; then
    return 0
  fi
  set_tool_variable_prefix "$1"
  local clones_variable="${TOOL_VARIABLE_PREFIX}_CLONES" repo destination
  while IFS="$FIELD_SEPARATOR" read -r repo destination; do
    if [[ -z $repo && -z $destination ]]; then
      continue
    fi
    case "$repo" in
      # Already a URL.
      *://* | git@*) ;;
      # owner/repo is short for a repo on GitHub.
      ?*/?*) repo="https://github.com/$repo.git" ;;
    esac
    set_normalized_destination "$destination"
    printf '%s\t%s\n' "$repo" "$NORMALIZED_DESTINATION"
  done <<<"${!clones_variable:-}"
}

# ─── What kind of link it is ────────────────────────────────────────────

# Finds out what kind of link this is, and sets LINK_IS_COPY, LINK_HAS_SECRETS
# and LINK_IS_SYSTEMD_UNIT. manifest.yml doesn't say it, the files do:
# - A destination outside the home folder gets a copy owned by root. Root must
#   not run files that the user can change.
# - A copied systemd unit with an [Install] part has to be turned on.
# - A file with op:// references is filled in from 1Password.
#   $1: the source, a path in config/
#   $2: the destination
set_link_kind() {
  local source="$1" destination="$2" content_variable
  LINK_IS_COPY=false
  LINK_HAS_SECRETS=false
  LINK_IS_SYSTEMD_UNIT=false

  set_variable_name_part "$source"
  content_variable="LINK_SOURCE_CONTENT_$VARIABLE_NAME_PART"
  if [[ -z ${!content_variable:-} ]]; then
    remember_source_content "$source" "$content_variable"
  fi

  if [[ $destination == /* ]]; then
    LINK_IS_COPY=true
    if [[ ${!content_variable} == *unit* && $destination == /etc/systemd/* ]]; then
      LINK_IS_SYSTEMD_UNIT=true
    fi
  elif [[ ${!content_variable} == *secrets* ]]; then
    LINK_HAS_SECRETS=true
  fi
}

# Looks into a source file and keeps what is in it in a variable, so that no
# file has to be searched twice in a run. The variable gets the word "checked",
# with "secrets" and "unit" after it when they apply.
#   $1: the source, a path in config/
#   $2: the name of the variable
remember_source_content() {
  local source_path content="checked"
  source_path="$DOTYARD_REPO/config/$1"
  if [[ -f $source_path ]]; then
    if grep -q 'op://' "$source_path" 2>/dev/null; then
      content+=" secrets"
    fi
    if grep -q '^\[Install\]' "$source_path" 2>/dev/null; then
      content+=" unit"
    fi
  fi
  printf -v "$2" '%s' "$content"
}

# ─── Showing destinations ───────────────────────────────────────────────

# Prints a destination as a full path.
#   $1: the destination
full_destination_path() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "$HOME/$1" ;;
  esac
}

# Prints a destination for messages: ~/... when it is in the home folder.
#   $1: the destination
shown_destination_path() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "~/$1" ;;
  esac
}
