# Asks the package manager which version of a package is installed or available.
#
# With pacman, apt and dnf, all installed packages are listed once and remembered,
# because asking about each one is slow.

# true while INSTALLED_PACKAGE_VERSIONS holds the installed packages.
INSTALLED_PACKAGES_LOADED=false

# Lists every installed package of the system's package manager once, into
# INSTALLED_PACKAGE_VERSIONS. Does nothing when that is another one than pacman, apt
# or dnf. Call it directly, not inside $(...), which would lose the list.
load_installed_packages() {
  local package_list package version package_status
  INSTALLED_PACKAGES_LOADED=false
  # The list with names below needs Bash 4. Every system with one of these has it.
  if ((BASH_VERSINFO[0] < 4)); then
    return 0
  fi
  case "$PKG_MANAGER" in
    pacman) package_list="$(pacman -Q 2>/dev/null)" || return 0 ;;
    apt) package_list="$(dpkg-query -W -f='${Package} ${Version} ${Status}\n' 2>/dev/null)" || return 0 ;;
    dnf) package_list="$(rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}\n' 2>/dev/null)" || return 0 ;;
    *) return 0 ;;
  esac
  unset INSTALLED_PACKAGE_VERSIONS
  declare -gA INSTALLED_PACKAGE_VERSIONS=()
  while read -r package version package_status; do
    # Only apt gives a status. It also lists packages that were removed.
    case "$package_status" in
      "" | "install ok installed" | "hold ok installed") ;;
      *) continue ;;
    esac
    if [[ -n $package ]]; then
      INSTALLED_PACKAGE_VERSIONS[$package]="$version"
    fi
  done <<<"$package_list"
  INSTALLED_PACKAGES_LOADED=true
}

# Says whether the list of load_installed_packages is about a package manager.
#   $1: the package manager
installed_packages_are_loaded_for() {
  if [[ $INSTALLED_PACKAGES_LOADED != true ]]; then
    return 1
  fi
  # Packages from the AUR are in pacman's list too.
  [[ $1 == "$PKG_MANAGER" ]] || { [[ $PKG_MANAGER == pacman ]] && list_has_word "yay paru" "$1"; }
}

# Prints the installed version of one package.
#   $1: the package manager
#   $2: the package
# Exit code: 1 when it isn't installed.
print_one_package_version() {
  local manager="$1" package="$2" answer
  if installed_packages_are_loaded_for "$manager" && [[ -n ${INSTALLED_PACKAGE_VERSIONS[$package]:-} ]]; then
    echo "${INSTALLED_PACKAGE_VERSIONS[$package]}"
    return 0
  fi
  # Not in the list: ask anyway. A hook can have installed it since, and pacman also
  # finds a package by a name that it provides, such as bash for sh.
  case "$manager" in
    pacman | yay | paru)
      answer="$(pacman -Q "$package" 2>/dev/null)" || return 1
      # "name version": keep what comes after the space.
      echo "${answer#* }"
      ;;
    apt)
      answer="$(dpkg-query -W -f='${Status} ${Version}' "$package" 2>/dev/null)" || return 1
      # A package that was removed can still be in the list, with another status.
      case "$answer" in
        # hold: the user told apt to keep this version (apt-mark hold).
        "install ok installed "* | "hold ok installed "*) echo "${answer##* }" ;;
        *) return 1 ;;
      esac
      ;;
    dnf)
      answer="$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$package" 2>/dev/null)" || return 1
      echo "$answer"
      ;;
    brew)
      answer="$(brew list --versions "$package" 2>/dev/null)" || return 1
      if [[ -z $answer ]]; then
        return 1
      fi
      echo "${answer#* }"
      ;;
    winget)
      # winget has no simple way to print only the version.
      winget list -e --id "$package" >/dev/null 2>&1 || return 1
      echo "installed"
      ;;
    choco | scoop | mise | cargo | npm) print_other_package_version "$manager" "$package" ;;
    *)
      return 1
      ;;
  esac
}

# Says whether a package manager has installed exactly this package. pacman also
# answers for a package that provides another one, but can't remove it by that name.
#   $1: the package manager
#   $2: the package
package_manager_has_package() {
  local installed_name
  case "$1" in
    pacman | yay | paru)
      installed_name="$(pacman -Qq "$2" 2>/dev/null)" || return 1
      [[ $installed_name == "$2" ]]
      ;;
    *) print_one_package_version "$1" "$2" >/dev/null ;;
  esac
}

# Prints the installed version of one package, for the package managers that a
# machine can have next to the system's own.
#   $1: the package manager
#   $2: the package
# Exit code: 1 when it isn't installed.
print_other_package_version() {
  local manager="$1" package="$2" answer version=""
  case "$manager" in
    choco)
      # Prints "name|version".
      answer="$(choco list --exact --limit-output "$package" 2>/dev/null)" || return 1
      version="${answer#*|}"
      ;;
    scoop)
      # A table with the name first. A package can be written as bucket/name, and with
      # a version, as name@1.2. The table has neither of them in the name.
      package="${package##*/}"
      answer="$(scoop list 2>/dev/null)" || return 1
      version="$(awk -v name="${package%%@*}" '$1 == name { print $2; exit }' <<<"$answer")"
      ;;
    mise)
      # Prints the folder of the package. Its last part is the version.
      answer="$(mise where "$package" 2>/dev/null)" || return 1
      version="${answer##*/}"
      ;;
    cargo)
      # Lines such as "ripgrep v14.1.0:".
      answer="$(cargo install --list 2>/dev/null)" || return 1
      version="$(awk -v name="$package" '$1 == name { sub(/^v/, "", $2); sub(/:$/, "", $2); print $2; exit }' <<<"$answer")"
      ;;
    npm)
      # The last line with a package is such as "└── cspell@8.1.0".
      answer="$(npm ls --global --prefix "$HOME/.local" --depth 0 "$package" 2>/dev/null)" || return 1
      version="$(awk 'NF > 1 { sub(/.*@/, "", $2); print $2; exit }' <<<"$answer")"
      ;;
  esac
  if [[ -z $version ]]; then
    return 1
  fi
  echo "$version"
}

# Prints the installed version of a tool's package. With several packages, they
# all have to be installed, and it prints the version of the first one.
#   $1: the package manager
#   $2: the package, or several with spaces between
# Exit code: 1 when one of them isn't installed.
print_package_version() {
  local manager="$1" package version first_version=""
  local -a packages
  # Not "for package in $2": a * in a name could then match files.
  read -r -a packages <<<"$2"
  for package in "${packages[@]}"; do
    version="$(print_one_package_version "$manager" "$package")" || return 1
    first_version="${first_version:-$version}"
  done
  if [[ -z $first_version ]]; then
    return 1
  fi
  echo "$first_version"
}

# Prints the version that would be installed. Nothing when that can't be found
# out. Dry runs show it.
#   $1: the package manager
#   $2: the package, or several with spaces between. Only the first one counts.
print_available_version() {
  local manager="$1" package="${2%% *}" answer
  case "$manager" in
    pacman)
      # Only pacman's own repos: installing doesn't look in the AUR either.
      answer="$(pacman -Si "$package" 2>/dev/null)" || return 0
      awk -F': ' '/^Version/ { print $2; exit }' <<<"$answer"
      ;;
    yay | paru)
      answer="$("$manager" -Si "$package" 2>/dev/null)" || return 0
      awk -F': ' '/^Version/ { print $2; exit }' <<<"$answer"
      ;;
    apt)
      answer="$(apt-cache policy "$package" 2>/dev/null)" || return 0
      awk '/Candidate:/ { if ($2 != "(none)") print $2; exit }' <<<"$answer"
      ;;
    dnf)
      dnf repoquery --latest-limit 1 --qf '%{version}-%{release}' "$package" 2>/dev/null | head -n 1 || true
      ;;
    brew)
      answer="$(brew info "$package" 2>/dev/null)" || return 0
      # The first line is "==> name: stable 1.2.3 (bottled)". Print the word
      # after "stable".
      awk 'NR == 1 { for (word = 1; word <= NF; word++) if ($word == "stable") { print $(word + 1); exit } }' <<<"$answer"
      ;;
    winget)
      answer="$(winget show -e --id "$package" 2>/dev/null)" || return 0
      awk -F': ' '/^Version/ { print $2; exit }' <<<"$answer"
      ;;
  esac
}

# Prints "name (version)", or only the name without a version.
#   $1: the name
#   $2: the version, or nothing
print_name_with_version() {
  if [[ -n $2 ]]; then
    echo "$1 ($2)"
  else
    echo "$1"
  fi
}
