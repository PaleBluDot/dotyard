# Asks the package manager which version of a package is installed or available.
#
# With pacman, all installed packages are listed once and remembered, because
# asking about each one is slow.

# Print the installed version of a package, or return 1 if it isn't
# installed. Asks the package manager, because a package name often isn't
# a command (bind provides dig and nslookup).
# Several names (a list in manifest.yml): all must be installed; prints the
# first one's version.
print_package_version() {
  local name first="" version
  for name in $1; do
    if ! version="$(print_one_package_version "$name")"; then
      return 1
    fi
    first="${first:-$version}"
  done
  if [[ -z $first ]]; then
    return 1
  fi
  echo "$first"
}

# Every installed pacman package and its version, read once in the main
# shell (load_pacman_packages) so each $(…) check is a lookup instead of a pacman
# call (~60 ms each, once per tool on every screen). A name that isn't in
# it still asks pacman: pacman -Q also finds provided names (sh -> bash).
# Needs an associative array (Bash 4); pacman machines have Bash 5.
PACMAN_PACKAGES_LOADED=false
load_pacman_packages() {
  PACMAN_PACKAGES_LOADED=false
  if [[ $PKG_MANAGER != pacman ]] || ((BASH_VERSINFO[0] < 4)) || ! command -v pacman >/dev/null 2>&1; then
    return 0
  fi
  local list name version
  list="$(pacman -Q 2>/dev/null)" || return 0
  unset PACMAN_PACKAGE_VERSIONS
  declare -gA PACMAN_PACKAGE_VERSIONS=()
  while read -r name version; do
    PACMAN_PACKAGE_VERSIONS[$name]="$version"
  done <<<"$list"
  PACMAN_PACKAGES_LOADED=true
}

print_one_package_version() {
  local package="$1" output
  case "$PKG_MANAGER" in
    pacman)
      # aur/<name>: installed from the AUR, but pacman -Q knows it all the same.
      package="${package#aur/}"
      if [[ $PACMAN_PACKAGES_LOADED == true && -n ${PACMAN_PACKAGE_VERSIONS[$package]:-} ]]; then
        echo "${PACMAN_PACKAGE_VERSIONS[$package]}"
        return 0
      fi
      output="$(pacman -Q "$package" 2>/dev/null)" || return 1
      echo "${output#* }"
      ;;
    apt)
      output="$(dpkg-query -W -f='${Status} ${Version}' "$package" 2>/dev/null)" || return 1
      case "$output" in
        "install ok installed "*) echo "${output##* }" ;;
        *) return 1 ;;
      esac
      ;;
    dnf)
      output="$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$package" 2>/dev/null)" || return 1
      echo "$output"
      ;;
    brew)
      output="$(brew list --versions "$package" 2>/dev/null)" || return 1
      if [[ -z $output ]]; then
        return 1
      fi
      echo "${output#* }"
      ;;
    winget)
      winget list -e --id "$package" >/dev/null 2>&1 || return 1
      echo "installed"
      ;;
    *)
      return 1
      ;;
  esac
}

# Print the version the package manager would install, or nothing.
# Used by dry runs, before anything is installed.
print_available_version() {
  local package="${1%% *}" output
  case "$PKG_MANAGER" in
    pacman)
      if [[ $package == aur/* ]]; then
        output="$(yay -Si "${package#aur/}" 2>/dev/null)" || return 0
      elif ! output="$(pacman -Si "$package" 2>/dev/null)"; then
        # not in the repos here: the AUR version, as _pm would install it
        command -v yay >/dev/null 2>&1 || return 0
        output="$(yay -Si "$package" 2>/dev/null)" || return 0
      fi
      awk -F': ' '/^Version/ { print $2; exit }' <<<"$output"
      ;;
    apt)
      output="$(apt-cache policy "$package" 2>/dev/null)" || return 0
      awk '/Candidate:/ { if ($2 != "(none)") print $2; exit }' <<<"$output"
      ;;
    dnf)
      dnf repoquery --latest-limit 1 --qf '%{version}-%{release}' "$package" 2>/dev/null | head -n 1 || true
      ;;
    brew)
      output="$(brew info "$package" 2>/dev/null)" || return 0
      # First line: "==> name: stable 1.2.3 (bottled)"
      awk 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "stable") { print $(i + 1); exit } }' <<<"$output"
      ;;
    winget)
      output="$(winget show -e --id "$package" 2>/dev/null)" || return 0
      awk -F': ' '/^Version/ { print $2; exit }' <<<"$output"
      ;;
  esac
}

# "name (version)" for summaries: the installed version, or in a dry run
# the version that would be installed.
print_name_with_version() {
  local name="$1" version="$2"
  if [[ -n $version ]]; then
    echo "$name ($version)"
  else
    echo "$name"
  fi
}
