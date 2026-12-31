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

# Prints the tools that dotyard installed a package for, each one once. Also a tool that is
# archived, or that dotyard doesn't know any more. Not the fonts, which are in the list too.
list_remembered_tools() {
  local tool listed_tools=""
  while read -r tool _; do
    if [[ -n $tool && $tool != "$REMEMBERED_FONT_START"* ]] && ! is_line_in_list "$tool" "$listed_tools"; then
      listed_tools+="$tool"$'\n'
      echo "$tool"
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

# Remembers a package that dotyard has just installed. Reads the file again first, also in
# forget_package: another dotyard can have changed it since. Not in a dry run, which only
# remembers its changes.
#   $1: the tool
#   $2: the package manager
#   $3: the package, only one
remember_package() {
  if [[ $DRY_RUN != true ]]; then
    load_remembered_packages
  fi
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
  if [[ $DRY_RUN != true ]]; then
    load_remembered_packages
  fi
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

# Does the same for the packages of every tool, at the start of link, unlink and wipe. The
# user can have removed one, or Ctrl-C can have come just after dotyard removed it.
#
# Only for pacman, apt and dnf, whose packages load_installed_packages has listed. Asking
# another package manager about every package would be slow. That happens later, for the
# tools that link and unlink really work on.
forget_all_packages_that_are_gone() {
  local tool manager package
  load_remembered_packages
  while read -r tool manager package; do
    if [[ -z $package ]] || ! installed_packages_are_loaded_for "$manager" ||
      [[ -n ${INSTALLED_PACKAGE_VERSIONS[$package]:-} ]]; then
      continue
    fi
    # This asks the package manager itself, to be sure.
    forget_packages_that_are_gone "$tool"
  done <<<"$REMEMBERED_PACKAGES"
}

# Writes REMEMBERED_PACKAGES to the file, but not in a dry run. When that fails,
# unlink leaves the package, so it is only a warning. It goes through a temporary file, so
# that a full disk or a stopped run leaves the old list whole.
write_remembered_packages() {
  local temporary_file=""
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  if ! mkdir -p "$LOG_DIR" 2>/dev/null ||
    ! temporary_file="$(mktemp "$PACKAGE_MANAGERS_FILE.XXXXXX" 2>/dev/null)" ||
    ! printf '%s' "$REMEMBERED_PACKAGES" 2>/dev/null >"$temporary_file" ||
    ! mv -f "$temporary_file" "$PACKAGE_MANAGERS_FILE" 2>/dev/null; then
    if [[ -n $temporary_file ]]; then
      rm -f "$temporary_file"
    fi
    log warn "can't write $(shorten_home_path "$PACKAGE_MANAGERS_FILE"), so dotyard doesn't remember which packages it installed"
  fi
}
