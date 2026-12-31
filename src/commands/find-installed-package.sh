# Finds out which package a tool came from, for dotyard add.
#
# First it asks the package manager which package the tool's command belongs to.
# When there is no answer, it looks for a package with the name of the tool.

# Prints the package that a tool was installed with. Nothing when it can't be
# found.
#   $1: the tool
find_package_of_tool() {
  local tool="$1" command_path real_command_path=""
  # type -P only finds programs on PATH. command -v would also find dotyard's own
  # functions and Bash's builtins, and those have no package.
  command_path="$(type -P "$tool" || true)"
  if [[ -z $command_path ]]; then
    # A config folder can have capitals that the command doesn't have.
    command_path="$(type -P "$(tr '[:upper:]' '[:lower:]' <<<"$tool")" || true)"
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

# Prints the package manager that can install an installed package again: the
# system's own, or yay or paru for a package from the AUR. Nothing when none can,
# such as for a package that the user built.
#   $1: the package, or nothing
print_manager_of_package() {
  # -Qm only finds packages that aren't in pacman's repos. That doesn't mean that
  # they are in the AUR, so yay or paru has to know the package.
  if [[ $PKG_MANAGER == pacman && -n $1 ]] && pacman -Qm "$1" >/dev/null 2>&1; then
    set_aur_helper
    if [[ -n $AUR_HELPER ]] && "$AUR_HELPER" -Si "$1" >/dev/null 2>&1; then
      echo "$AUR_HELPER"
    fi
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
    # "neovim: /usr/bin/nvim", or "bat, bat-extras: ..." for a file of several
    # packages: keep the first name. A line that starts with "diversion by" is a
    # note about a moved file, and has no package.
    package="$(awk '!/^diversion by / { sub(/[:,].*/, ""); print; exit }' <<<"$answer")"
  fi
  if [[ -z $package ]]; then
    # ii means installed.
    package="$(dpkg -l "$tool" 2>/dev/null | awk '/^ii/ { print $2; exit }' || true)"
  fi
  echo "$package"
}

# Asks rpm for the name of an installed package. When there is none, rpm prints a
# message such as "package bat is not installed" where the name should be. So its
# answer only counts when it succeeds.
#   $@: what to ask: a package, or -f and a path
# Exit code: 1 when there is no such package.
print_rpm_package_name() {
  local answer
  answer="$(rpm -q --qf '%{NAME}\n' "$@" 2>/dev/null)" || return 1
  # One line for each match. The first one is enough.
  echo "${answer%%$'\n'*}"
}

# Prints the dnf package of a tool.
#   $1: the tool
#   $2: the path of its command, or nothing
#   $3: the same path without links
find_dnf_package() {
  local tool="$1" command_path="$2" real_command_path="$3" package=""
  if [[ -n $command_path ]]; then
    package="$(print_rpm_package_name -f "$real_command_path" || print_rpm_package_name -f "$command_path" || true)"
  fi
  if [[ -z $package ]]; then
    package="$(print_rpm_package_name "$tool" || true)"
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
    # A table with the name first and then the Id. Only the line of this tool
    # counts: winget also prints titles, and messages when it finds nothing.
    winget list -e --name "$1" 2>/dev/null | awk -v tool="$1" '$1 == tool { print $2; exit }' || true
  fi
}
