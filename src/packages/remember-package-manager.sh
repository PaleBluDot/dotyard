# Remembers which package manager installed a tool.
#
# A tool can have a package in more than one package manager, and which one is
# used depends on what the machine has. unlink has to use the same one as link,
# also when another one was added since.

# One line for each tool that dotyard installed: the tool, the package manager,
# and the package or packages, with spaces between.
PACKAGE_MANAGERS_FILE="$LOG_DIR/package-managers"

# The lines of that file. Set by load_remembered_packages.
REMEMBERED_PACKAGES=""

# Set by set_remembered_package. Empty when nothing is remembered.
REMEMBERED_MANAGER=""
REMEMBERED_PACKAGE=""

# Reads the file into REMEMBERED_PACKAGES.
load_remembered_packages() {
  REMEMBERED_PACKAGES=""
  if [[ -r $PACKAGE_MANAGERS_FILE ]]; then
    REMEMBERED_PACKAGES="$(<"$PACKAGE_MANAGERS_FILE")"$'\n'
  fi
}

# Puts in REMEMBERED_MANAGER and REMEMBERED_PACKAGE how dotyard installed a tool.
#   $1: the tool
set_remembered_package() {
  local tool manager package
  REMEMBERED_MANAGER=""
  REMEMBERED_PACKAGE=""
  # Most tools aren't in the list, and this is quicker than reading all lines.
  if [[ $'\n'$REMEMBERED_PACKAGES != *$'\n'"$1 "* ]]; then
    return 0
  fi
  while read -r tool manager package; do
    if [[ $tool == "$1" ]]; then
      REMEMBERED_MANAGER="$manager"
      REMEMBERED_PACKAGE="$package"
    fi
  done <<<"$REMEMBERED_PACKAGES"
}

# Remembers how a tool was installed.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
remember_package() {
  forget_package "$1"
  REMEMBERED_PACKAGES+="$1 $2 $3"$'\n'
  write_remembered_packages
}

# Forgets how a tool was installed.
#   $1: the tool
forget_package() {
  local line other_lines=""
  set_remembered_package "$1"
  if [[ -z $REMEMBERED_MANAGER ]]; then
    return 0
  fi
  while IFS= read -r line; do
    if [[ -n $line && $line != "$1 "* ]]; then
      other_lines+="$line"$'\n'
    fi
  done <<<"$REMEMBERED_PACKAGES"
  REMEMBERED_PACKAGES="$other_lines"
  write_remembered_packages
}

# Writes REMEMBERED_PACKAGES to the file, but not in a dry run. When that fails,
# unlink uses the first package manager that works, so it is only a warning.
write_remembered_packages() {
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  if ! mkdir -p "$LOG_DIR" 2>/dev/null || ! printf '%s' "$REMEMBERED_PACKAGES" 2>/dev/null >"$PACKAGE_MANAGERS_FILE"; then
    log warn "can't write $(shorten_home_path "$PACKAGE_MANAGERS_FILE"); dotyard won't remember which package manager it used"
  fi
}
