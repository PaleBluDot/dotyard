# Writes and removes the sections for one tool in the user's dotyard.conf.
#
# add writes a section only when the manifests and the defaults don't fit the
# tool. remove takes that section away again. Everything else in the file is the
# user's, and stays as it is.

# The package that add has to write for a new tool. Both are empty when there is
# nothing to write. Set by set_package_to_write.
PACKAGE_MANAGER_TO_WRITE=""
PACKAGE_TO_WRITE=""

# Says whether a word is one of the packages that a package manager installs for
# a tool.
#   $1: the tool
#   $2: the package manager
#   $3: the package
package_is_listed() {
  set_listed_package "$1" "$2" && list_has_word "$LISTED_PACKAGE" "$3"
}

# Finds out whether a new tool needs a package section of its own, and sets
# PACKAGE_MANAGER_TO_WRITE and PACKAGE_TO_WRITE.
#   $1: the tool
#   $2: the package manager that has the installed package
#   $3: the installed package, or nothing when none was found
set_package_to_write() {
  local tool="$1" manager="$2" package="$3"
  PACKAGE_MANAGER_TO_WRITE=""
  PACKAGE_TO_WRITE=""
  # What the user wrote is never changed.
  if [[ -z $manager ]] || tool_field_equals "$tool" SOURCE_package user; then
    return 0
  fi
  if [[ -z $package ]]; then
    # Without a manifest, the package would only be a guess: the tool's name. A
    # later link would try to install that, and fail.
    if [[ -f $SHIPPED_MANIFESTS_FOLDER/$tool.conf ]] && tool_has_package_here "$tool"; then
      return 0
    fi
    # Installed in a way dotyard doesn't know. A - means: only check the command.
    package="-"
  elif package_is_listed "$tool" "$manager" "$package"; then
    return 0
  elif [[ $manager == yay || $manager == paru ]] && package_is_listed "$tool" pacman "$package"; then
    # A pacman package that isn't in its repos comes from the AUR by itself.
    return 0
  fi
  PACKAGE_MANAGER_TO_WRITE="$manager"
  PACKAGE_TO_WRITE="$package"
}

# Says whether a tool links its whole folder to ~/.config, as add does.
#   $1: the tool
tool_links_whole_folder() {
  is_line_in_list "$1"$'\t'".config/$1" "$(list_wanted_links "$1")"
}

# Writes one line in a section for a tool. In a dry run it only says so.
#   $1: the tool
#   $2: package or link
#   $3: the key
#   $4: the value
# Exit code: 1 when the file couldn't be written.
write_tool_section() {
  local tool="$1" section="$1.$2" key="$3" value="$4" shown_conf_file
  shown_conf_file="$(shorten_home_path "$DOTYARD_CONF_FILE")"
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would write in $shown_conf_file: [[$section]] $key = $value"
    return 0
  fi
  if [[ ! -f $DOTYARD_CONF_FILE ]]; then
    mkdir -p "$CONFIG_DIR" || return 1
    echo "# This machine's own changes to dotyard's manifests." >"$DOTYARD_CONF_FILE" || return 1
  fi
  if ! set_conf_value "$DOTYARD_CONF_FILE" "$section" "$key" "$value"; then
    log error "$tool: couldn't write [[$section]] in $shown_conf_file"
    return 1
  fi
  log success "$tool: wrote [[$section]] $key = $value in $shown_conf_file"
}

# Prints the values in one section for a tool, one per line, as "key = value".
#   $1: the tool
#   $2: the section: package or link
list_values_in_section() {
  local line_number tool section platform key value
  while IFS="$CONF_SEPARATOR" read -r line_number tool section platform key value; do
    if [[ $tool == "$1" && $section == "$2" && -z $platform && -n $key ]]; then
      echo "$key = $value"
    fi
  done < <(read_conf_file "$DOTYARD_CONF_FILE" settings 2>/dev/null || true)
}

# Removes the sections that add writes for a tool: a package section with one
# line, and a link section with only the link that add makes. Others are the
# user's own work, so those stay and the user is told. In a dry run it only says
# what would happen.
#   $1: the tool
# Exit code: 1 when the file couldn't be written.
remove_tool_sections() {
  local tool="$1" section values shown_conf_file
  if [[ ! -f $DOTYARD_CONF_FILE ]]; then
    return 0
  fi
  shown_conf_file="$(shorten_home_path "$DOTYARD_CONF_FILE")"
  for section in package link; do
    values="$(list_values_in_section "$tool" "$section")"
    if [[ -z $values ]]; then
      continue
    fi
    if [[ $values == *$'\n'* || ($section == link && $values != "folder = ~/.config/$tool") ]]; then
      log warn "$tool: left your own [[$tool.$section]] in $shown_conf_file"
    elif [[ $DRY_RUN == true ]]; then
      log info "dry run, would remove from $shown_conf_file: [[$tool.$section]] $values"
    else
      remove_conf_section "$DOTYARD_CONF_FILE" "$tool.$section" || return 1
      log success "$tool: removed [[$tool.$section]] $values from $shown_conf_file"
    fi
  done
}
