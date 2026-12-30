# Remembers which packages dotyard installed, and with which package manager.
#
# unlink and wipe remove only these. So a package that the user already had stays,
# and one that dotyard installed goes with the package manager that did it, also
# when the manifest has changed since.

# One line for each package that dotyard installed: the tool, the package manager
# and the package, with a space between.
PACKAGE_MANAGERS_FILE="$LOG_DIR/package-managers"

# The same lines for the packages that are being installed now. The file is only there
# during a call of the package manager. When dotyard is gone before the call has ended,
# as after a power cut, the next run looks here what was installed.
UNFINISHED_INSTALL_FILE="$LOG_DIR/packages-being-installed"

# What is being installed now, as in that file. Empty when nothing is.
PACKAGES_BEING_INSTALLED=""

# The lines of PACKAGE_MANAGERS_FILE. Set by load_remembered_packages.
REMEMBERED_PACKAGES=""

# Set by set_remembered_manager. Empty when nothing is remembered.
REMEMBERED_MANAGER=""

# Reads the file into REMEMBERED_PACKAGES. A command that changes something also adds what
# a run that was cut off has installed. The others must not write.
load_remembered_packages() {
  REMEMBERED_PACKAGES=""
  if [[ -r $PACKAGE_MANAGERS_FILE ]]; then
    REMEMBERED_PACKAGES="$(<"$PACKAGE_MANAGERS_FILE")"$'\n'
  fi
  case "$COMMAND_NAME" in
    link | unlink | update | wipe | setup | add | remove | archive) remember_unfinished_install ;;
  esac
}

# Writes PACKAGES_BEING_INSTALLED to its file, just before the package manager starts. All
# of them are packages that aren't installed yet. Not being able to write is no reason to
# stop: the file only matters when this run is cut off.
save_packages_being_installed() {
  if [[ $DRY_RUN != true ]]; then
    { mkdir -p "$LOG_DIR" && printf '%s\n' "$PACKAGES_BEING_INSTALLED" >"$UNFINISHED_INSTALL_FILE"; } 2>/dev/null || true
  fi
}

# The package manager is done, and what it installed is remembered.
forget_packages_being_installed() {
  PACKAGES_BEING_INSTALLED=""
  if [[ $DRY_RUN != true ]]; then
    rm -f "$UNFINISHED_INSTALL_FILE"
  fi
}

# Remembers what a run that was cut off has installed. Does nothing without one.
remember_unfinished_install() {
  local tool manager package
  if [[ ! -r $UNFINISHED_INSTALL_FILE ]]; then
    return 0
  fi
  while read -r tool manager package; do
    if [[ -n $package ]] && package_manager_has_package "$manager" "$package"; then
      remember_package "$tool" "$manager" "$package"
    fi
  done <"$UNFINISHED_INSTALL_FILE"
  if [[ $DRY_RUN != true ]]; then
    rm -f "$UNFINISHED_INSTALL_FILE"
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
# package that the user installs later would count as dotyard's.
#   $1: the tool
forget_packages_that_are_gone() {
  local manager package
  while read -r manager package; do
    if [[ -n $package ]] && ! package_manager_has_package "$manager" "$package"; then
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
