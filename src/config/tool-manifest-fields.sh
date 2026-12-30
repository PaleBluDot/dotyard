# One tool's fields, for this platform.
#
# Its package, its command, where its links go and what kind of link each one
# is, and the git repos it needs cloned. The defaults are filled in here.
#
# The functions that start with "set" put their answer in a variable instead of
# printing it. They are for the lists of all tools: $(...) starts a new process
# every time, and that adds up.

LISTED_PACKAGE=""           # set by set_listed_package
TOOL_PACKAGE=""             # set by set_tool_package
TOOL_PACKAGE_MANAGER=""     # set by set_tool_package too
TOOL_COMMAND=""             # set by set_tool_command
LINK_SOURCE=""              # set by set_source_of_link
NORMALIZED_DESTINATION=""   # set by set_normalized_destination

# What kind of link it is, true or false. Set by set_link_kind.
LINK_IS_COPY=false           # a copy owned by root, outside the home folder
LINK_HAS_SECRETS=false       # a file filled in from 1Password
LINK_IS_SYSTEMD_UNIT=false   # a copied systemd unit that has to be turned on

# ─── Package and command ────────────────────────────────────────────────

# Finds what one package manager installs for a tool, and puts it in
# LISTED_PACKAGE. A - means that the tool is part of the system.
#   $1: the tool
#   $2: the package manager
# Exit code: 1 when that package manager doesn't have the tool.
set_listed_package() {
  local tool="$1" manager="$2" package_variable
  LISTED_PACKAGE=""
  set_tool_variable_prefix "$tool"
  package_variable="${TOOL_VARIABLE_PREFIX}_PACKAGE_$manager"
  if [[ -n ${!package_variable:-} ]]; then
    # Every value starts with an = sign.
    LISTED_PACKAGE="${!package_variable#=}"
    return 0
  fi
  # The default: the tool's own name, with the system's package manager. Not for
  # a tool that is only a hook.
  if [[ $manager == "$PKG_MANAGER" ]] && tool_field_equals "$tool" SOURCE_package "" &&
    tool_field_equals "$tool" IS_SET_UP 1; then
    LISTED_PACKAGE="$tool"
    return 0
  fi
  return 1
}

# Says whether a package manager can be used on this machine.
#   $1: the package manager
package_manager_works() {
  # The two for the AUR refuse to run as root.
  if [[ ($1 == yay || $1 == paru) && $EUID -eq 0 ]]; then
    return 1
  fi
  command -v "$1" >/dev/null 2>&1
}

# Prints the package of a tool on this machine. Several packages are separated
# by spaces. Nothing when there is nothing to install here.
#   $1: the tool
print_tool_package() {
  set_tool_package "$1"
  echo "$TOOL_PACKAGE"
}

# Puts the same in TOOL_PACKAGE, and its package manager in TOOL_PACKAGE_MANAGER.
# That is the one that installed the tool. For a tool that dotyard didn't install,
# it is the first one that has the tool and works on this machine.
#   $1: the tool
set_tool_package() {
  local tool="$1" manager
  load_manifest
  TOOL_PACKAGE=""
  TOOL_PACKAGE_MANAGER=""
  set_remembered_package "$tool"
  if [[ -n $REMEMBERED_MANAGER ]]; then
    TOOL_PACKAGE_MANAGER="$REMEMBERED_MANAGER"
    TOOL_PACKAGE="$REMEMBERED_PACKAGE"
    # The packages can have changed since then. When this package manager doesn't
    # have the tool any more, the remembered ones are still right.
    if set_listed_package "$tool" "$REMEMBERED_MANAGER"; then
      TOOL_PACKAGE="$LISTED_PACKAGE"
    fi
  else
    for manager in $PLATFORM_PACKAGE_MANAGERS; do
      if ! set_listed_package "$tool" "$manager"; then
        continue
      fi
      # Keep the first one even when it doesn't work here. Installing then says
      # which package manager is missing.
      if [[ -z $TOOL_PACKAGE_MANAGER ]]; then
        TOOL_PACKAGE_MANAGER="$manager"
        TOOL_PACKAGE="$LISTED_PACKAGE"
      fi
      if [[ $LISTED_PACKAGE == - ]] || package_manager_works "$manager"; then
        TOOL_PACKAGE_MANAGER="$manager"
        TOOL_PACKAGE="$LISTED_PACKAGE"
        break
      fi
    done
  fi
  # Part of the system: nothing to install.
  if [[ $TOOL_PACKAGE == - ]]; then
    TOOL_PACKAGE=""
  fi
}

# Prints the command that shows a tool is installed. The default is the name of
# the tool.
#   $1: the tool
print_tool_command() {
  set_tool_command "$1"
  echo "$TOOL_COMMAND"
}

# Puts the same in TOOL_COMMAND. The command can be different for each package
# manager.
#   $1: the tool
set_tool_command() {
  local command_variable
  set_tool_package "$1"
  set_tool_variable_prefix "$1"
  TOOL_COMMAND="$1"
  for command_variable in "${TOOL_VARIABLE_PREFIX}_COMMAND_all" "${TOOL_VARIABLE_PREFIX}_COMMAND_$TOOL_PACKAGE_MANAGER"; do
    if [[ -n ${!command_variable:-} ]]; then
      TOOL_COMMAND="${!command_variable#=}"
    fi
  done
}

# ─── Links and clones ───────────────────────────────────────────────────

# Takes $HOME/ or ~/ off the start of a destination in a .conf file, and puts
# the rest in NORMALIZED_DESTINATION. Another full path stays as it is: that is
# a system file.
#   $1: the destination
set_normalized_destination() {
  NORMALIZED_DESTINATION="$1"
  case "$1" in
    # In single quotes, because the file has these characters literally.
    '$HOME/'*) NORMALIZED_DESTINATION="${1#\$HOME/}" ;;
    '${HOME}/'*) NORMALIZED_DESTINATION="${1#\$\{HOME\}/}" ;;
    '~/'*) NORMALIZED_DESTINATION="${1#\~/}" ;;
    "$HOME/"*) NORMALIZED_DESTINATION="${1#"$HOME"/}" ;;
  esac
}

# Prints the links of a tool, one per line: the source, a tab, and the
# destination. The source is a path in config/. The destination is a path in the
# home folder, or a full path for a system file. Prints nothing for a tool that
# isn't used here, and leaves out links that aren't for this platform and
# sources that the dotfiles repo doesn't have.
#   $1: the tool
list_tool_links() {
  local source destination
  if ! tool_is_used_here "$1"; then
    return 0
  fi
  while IFS=$'\t' read -r source destination; do
    if [[ -n $source && -e $DOTYARD_REPO/config/$source ]]; then
      printf '%s\t%s\n' "$source" "$destination"
    fi
  done <<<"$(list_wanted_links "$1")"
}

# Prints the same lines for every link this platform should have, also when the
# dotfiles repo doesn't have the source.
#   $1: the tool
list_wanted_links() {
  local tool="$1" wanted_platform path platform destination links_variable listed_paths=""
  load_manifest
  if tool_field_equals "$tool" SOURCE_link ""; then
    # The default: the whole folder.
    printf '%s\t%s\n' "$tool" ".config/$tool"
    return 0
  fi
  links_variable="${TOOL_VARIABLE_PREFIX}_LINKS"
  # The most specific platform goes first: arch, then linux, then all. A path
  # that was printed already is skipped after that.
  for wanted_platform in $PLATFORM_KEYS; do
    while IFS="$FIELD_SEPARATOR" read -r path platform destination; do
      if [[ $platform == "$wanted_platform" ]] && ! is_line_in_list "$path" "$listed_paths"; then
        listed_paths+="$path"$'\n'
        set_source_of_link "$tool" "$path"
        set_normalized_destination "$destination"
        printf '%s\t%s\n' "$LINK_SOURCE" "$NORMALIZED_DESTINATION"
      fi
    done <<<"${!links_variable:-}"
  done
}

# Turns the key of a link into a path in config/, and puts it in LINK_SOURCE.
#   $1: the tool
#   $2: the key: folder, a path in the tool's folder, or ../ and a path in
#       another folder of config/
set_source_of_link() {
  case "$2" in
    folder) LINK_SOURCE="$1" ;;
    ../*) LINK_SOURCE="${2#../}" ;;
    *) LINK_SOURCE="$1/$2" ;;
  esac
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
# and LINK_IS_SYSTEMD_UNIT. The manifest doesn't say it, the files do:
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
