# Asks the package manager which version of a package is installed or available.
#
# With pacman, all installed packages are listed once and remembered, because
# asking about each one is slow.

# true while PACMAN_PACKAGE_VERSIONS holds the installed packages.
PACMAN_PACKAGES_LOADED=false

# Lists every installed pacman package once, into PACMAN_PACKAGE_VERSIONS. Does
# nothing with another package manager. Call it directly, not inside $(...),
# which would lose the list.
load_pacman_packages() {
  local package_list package version
  PACMAN_PACKAGES_LOADED=false
  # The list with names below needs Bash 4. Every system with pacman has it.
  if [[ $PKG_MANAGER != pacman ]] || ((BASH_VERSINFO[0] < 4)) || ! command -v pacman >/dev/null 2>&1; then
    return 0
  fi
  package_list="$(pacman -Q 2>/dev/null)" || return 0
  unset PACMAN_PACKAGE_VERSIONS
  declare -gA PACMAN_PACKAGE_VERSIONS=()
  while read -r package version; do
    PACMAN_PACKAGE_VERSIONS[$package]="$version"
  done <<<"$package_list"
  PACMAN_PACKAGES_LOADED=true
}

# Prints the installed version of one package.
#   $1: the package
# Exit code: 1 when it isn't installed.
print_one_package_version() {
  local package="$1" answer
  case "$PKG_MANAGER" in
    pacman)
      # aur/<name> in manifest.yml means it comes from the AUR. Once installed,
      # pacman knows it by its plain name.
      package="${package#aur/}"
      if [[ $PACMAN_PACKAGES_LOADED == true && -n ${PACMAN_PACKAGE_VERSIONS[$package]:-} ]]; then
        echo "${PACMAN_PACKAGE_VERSIONS[$package]}"
        return 0
      fi
      # Not in the list: ask anyway. pacman also finds a package by a name that
      # it provides, such as bash for sh.
      answer="$(pacman -Q "$package" 2>/dev/null)" || return 1
      # "name version": keep what comes after the space.
      echo "${answer#* }"
      ;;
    apt)
      answer="$(dpkg-query -W -f='${Status} ${Version}' "$package" 2>/dev/null)" || return 1
      # A package that was removed can still be in the list, with another status.
      case "$answer" in
        "install ok installed "*) echo "${answer##* }" ;;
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
    *)
      return 1
      ;;
  esac
}

# Prints the installed version of a tool's package. With several packages, they
# all have to be installed, and it prints the version of the first one.
#   $1: the package, or several with spaces between
# Exit code: 1 when one of them isn't installed.
print_package_version() {
  local package version first_version=""
  # Not quoted on purpose: one word for each package.
  for package in $1; do
    version="$(print_one_package_version "$package")" || return 1
    first_version="${first_version:-$version}"
  done
  if [[ -z $first_version ]]; then
    return 1
  fi
  echo "$first_version"
}

# Prints the version that would be installed. Nothing when that can't be found
# out. Dry runs show it.
#   $1: the package, or several with spaces between. Only the first one counts.
print_available_version() {
  local package="${1%% *}" answer
  case "$PKG_MANAGER" in
    pacman)
      if [[ $package == aur/* ]]; then
        answer="$(yay -Si "${package#aur/}" 2>/dev/null)" || return 0
      elif ! answer="$(pacman -Si "$package" 2>/dev/null)"; then
        # Not in pacman's repos: look in the AUR, as installing would do.
        command -v yay >/dev/null 2>&1 || return 0
        answer="$(yay -Si "$package" 2>/dev/null)" || return 0
      fi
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
