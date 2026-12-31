# Remembers which packages dotyard installed, and with which package manager.
#
# unlink and wipe remove only these. So a package that the user already had stays,
# and one that dotyard installed goes with the package manager that did it, also
# when the manifest has changed since.

# One line for each package that dotyard installed: the tool, the package manager
# and the package, with a space between.
PACKAGE_MANAGERS_FILE="$LOG_DIR/package-managers"

# The lines of that file. Set by load_remembered_packages.
REMEMBERED_PACKAGES=""

# Set by set_remembered_manager. Empty when nothing is remembered.
REMEMBERED_MANAGER=""

# Reads the file into REMEMBERED_PACKAGES.
load_remembered_packages() {
  REMEMBERED_PACKAGES=""
  if [[ -r $PACKAGE_MANAGERS_FILE ]]; then
    REMEMBERED_PACKAGES="$(<"$PACKAGE_MANAGERS_FILE")"$'\n'
  fi
}

# Puts the package manager that installed a tool in REMEMBERED_MANAGER.
#   $1: the tool
set_remembered_manager() {
  local tool manager package
  REMEMBERED_MANAGER=""
  # Most tools aren't in the list, and this is quicker than reading all lines.
  if [[ $'\n'$REMEMBERED_PACKAGES != *$'\n'"$1 "* ]]; then
    return 0
  fi
  while read -r tool manager package; do
    if [[ $tool == "$1" ]]; then
      REMEMBERED_MANAGER="$manager"
    fi
  done <<<"$REMEMBERED_PACKAGES"
}

# Prints the packages that dotyard installed for a tool, one per line: the package
# manager, a space, and the package.
#   $1: the tool
list_remembered_packages() {
  local tool manager package
  while read -r tool manager package; do
    if [[ $tool == "$1" ]]; then
      echo "$manager $package"
    fi
  done <<<"$REMEMBERED_PACKAGES"
}

# Remembers a package that dotyard has just installed.
#   $1: the tool
#   $2: the package manager
#   $3: the package, only one
remember_package() {
  if ! is_line_in_list "$1 $2 $3" "$REMEMBERED_PACKAGES"; then
    REMEMBERED_PACKAGES+="$1 $2 $3"$'\n'
    write_remembered_packages
  fi
}

# Forgets one package.
#   $1: the tool
#   $2: the package manager
#   $3: the package, only one
forget_package() {
  local other_lines
  other_lines="$(print_list_without "$1 $2 $3" "$REMEMBERED_PACKAGES")"
  # $(...) takes off the last newline.
  REMEMBERED_PACKAGES="${other_lines:+$other_lines$'\n'}"
  write_remembered_packages
}

# Forgets the packages of a tool that aren't installed any more. Otherwise a
# package that the user installs later would count as dotyard's. A font that dotyard
# downloaded has release as its package manager, and isn't a package.
#   $1: the tool
forget_packages_that_are_gone() {
  local manager package
  while read -r manager package; do
    if [[ -n $package && $manager != release ]] && ! package_manager_has_package "$manager" "$package"; then
      log debug "$1: $manager doesn't have $package any more, so forgot that dotyard installed it"
      forget_package "$1" "$manager" "$package"
    fi
  done <<<"$(list_remembered_packages "$1")"
}

# Writes REMEMBERED_PACKAGES to the file, but not in a dry run. When that fails,
# unlink leaves the package, so it is only a warning.
write_remembered_packages() {
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  if ! mkdir -p "$LOG_DIR" 2>/dev/null || ! printf '%s' "$REMEMBERED_PACKAGES" 2>/dev/null >"$PACKAGE_MANAGERS_FILE"; then
    log warn "can't write $(shorten_home_path "$PACKAGE_MANAGERS_FILE"), so dotyard doesn't remember which packages it installed"
  fi
}
