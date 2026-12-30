# Finds out which package a tool came from, for dotyard add.
#
# First it asks the package manager which package the tool's command belongs to.
# When there is no answer, it looks for a package with the name of the tool.

# Prints the package that a tool was installed with. Nothing when it can't be
# found.
#   $1: the tool
find_package_of_tool() {
  local tool="$1" command_path real_command_path=""
  command_path="$(command -v "$tool" 2>/dev/null || true)"
  if [[ -z $command_path ]]; then
    # A config folder can have capitals that the command doesn't have.
    command_path="$(command -v "$(tr '[:upper:]' '[:lower:]' <<<"$tool")" 2>/dev/null || true)"
  fi
  if [[ -n $command_path ]]; then
    # The package manager knows the file itself, and not always a link to it.
    real_command_path="$(readlink -f "$command_path" 2>/dev/null || echo "$command_path")"
  fi
  case "$PKG_MANAGER" in
    pacman) find_pacman_package "$tool" "$command_path" "$real_command_path" ;;
    apt) find_apt_package "$tool" "$command_path" "$real_command_path" ;;
    dnf) find_dnf_package "$tool" "$command_path" "$real_command_path" ;;
    brew) find_brew_package "$tool" ;;
    winget) find_winget_package "$tool" ;;
  esac
}

# Prints the pacman package of a tool.
#   $1: the tool
#   $2: the path of its command, or nothing
#   $3: the same path without links
find_pacman_package() {
  local tool="$1" command_path="$2" real_command_path="$3" answer package=""
  if [[ -n $command_path ]]; then
    answer="$(pacman -Qo "$real_command_path" 2>/dev/null || pacman -Qo "$command_path" 2>/dev/null || true)"
    # "/usr/bin/nvim is owned by neovim 0.11": print the word after "by".
    package="$(awk '{ for (word = 1; word <= NF; word++) if ($word == "by") { print $(word + 1); exit } }' <<<"$answer")"
  fi
  if [[ -z $package ]]; then
    package="$(pacman -Q "$tool" 2>/dev/null | awk '{ print $1 }' || true)"
  fi
  echo "$package"
}

# Prints the package manager for an installed package: the system's own, or the
# one for the AUR when the package isn't in pacman's repos.
#   $1: the package, or nothing
print_manager_of_package() {
  # -Qm only finds packages that aren't in pacman's repos.
  if [[ $PKG_MANAGER == pacman && -n $1 ]] && pacman -Qm "$1" >/dev/null 2>&1; then
    set_aur_helper
    echo "${AUR_HELPER:-yay}"
  else
    echo "$PKG_MANAGER"
  fi
}

# Prints the apt package of a tool.
#   $1: the tool
#   $2: the path of its command, or nothing
#   $3: the same path without links
find_apt_package() {
  local tool="$1" command_path="$2" real_command_path="$3" answer package=""
  if [[ -n $command_path ]]; then
    answer="$(dpkg -S "$real_command_path" 2>/dev/null || dpkg -S "$command_path" 2>/dev/null || true)"
    # "neovim: /usr/bin/nvim": keep what comes before the first colon.
    package="${answer%%:*}"
  fi
  if [[ -z $package ]]; then
    # ii means installed.
    package="$(dpkg -l "$tool" 2>/dev/null | awk '/^ii/ { print $2; exit }' || true)"
  fi
  echo "$package"
}

# Prints the dnf package of a tool.
#   $1: the tool
#   $2: the path of its command, or nothing
#   $3: the same path without links
find_dnf_package() {
  local tool="$1" command_path="$2" real_command_path="$3" package=""
  if [[ -n $command_path ]]; then
    package="$(rpm -q --qf '%{NAME}' -f "$real_command_path" 2>/dev/null || rpm -q --qf '%{NAME}' -f "$command_path" 2>/dev/null || true)"
  fi
  # rpm prints this message where the name should be.
  if [[ -z $package || $package == *"is not owned"* ]]; then
    package="$(rpm -q --qf '%{NAME}' "$tool" 2>/dev/null || true)"
  fi
  if [[ $package == *"is not owned"* ]]; then
    package=""
  fi
  echo "$package"
}

# Prints the Homebrew package of a tool: a formula, or else a cask (an app).
#   $1: the tool
find_brew_package() {
  if command -v brew >/dev/null 2>&1; then
    brew list --formula -1 2>/dev/null | grep -x "$1" || brew list --cask -1 2>/dev/null | grep -x "$1" || true
  fi
}

# Prints the winget package of a tool.
#   $1: the tool
find_winget_package() {
  if command -v winget >/dev/null 2>&1; then
    # The first two lines are the titles of the table.
    winget list -e --name "$1" 2>/dev/null | awk 'NR > 2 { print $2; exit }' || true
  fi
}
