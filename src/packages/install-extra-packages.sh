# Installs the packages in [[packages]] of dotyard.conf: the ones that aren't a tool
# with a config.
#
# They are only ever installed. unlink and wipe leave them alone.

# The extra packages that couldn't be installed, with commas between. Set by
# install_extra_packages.
FAILED_EXTRA_PACKAGES=""

# Prints the packages in [[packages]] for one package manager, on one line with a
# space between. Nothing when it has none.
#   $1: the package manager
print_extra_packages() {
  local wanted_manager="$1" manager packages
  local -a package_names
  load_machine_config
  while read -r manager packages; do
    if [[ $manager == "$wanted_manager" ]]; then
      # The user can have put several spaces or tabs between the names.
      read -r -a package_names <<<"$packages"
      echo "${package_names[*]}"
    fi
  done <<<"$EXTRA_PACKAGES"
}

# Says whether a package is in [[packages]], so that the user wants it also without
# the tool it belongs to.
#   $1: the package manager
#   $2: the package
package_is_in_extra_packages() {
  local manager
  local -a managers=("$1")
  # These three install into the same list of packages.
  if list_has_word "pacman yay paru" "$1"; then
    managers=(pacman yay paru)
  fi
  for manager in "${managers[@]}"; do
    if list_has_word "$(print_extra_packages "$manager")" "$2"; then
      return 0
    fi
  done
  return 1
}

# Says whether dotyard can install extra packages with a package manager on this
# machine: it has to belong to this platform, and it has to work.
#   $1: the package manager
can_install_extra_packages_with() {
  list_has_word "$PLATFORM_PACKAGE_MANAGERS" "$1" && package_manager_works "$1"
}

# Installs one extra package when it is missing. It isn't remembered as installed by
# dotyard, as the package of a tool is: unlink and wipe would remove it then.
#   $1: the package manager
#   $2: the package
# Exit code: 1 when it failed, after saying so.
install_extra_package() {
  local manager="$1" package="$2"
  if print_one_package_version "$manager" "$package" >/dev/null; then
    log debug "extra package $package: already installed"
    return 0
  fi
  log info "extra package $package: not installed, installing it with $manager"
  if ! run_package_manager install "$manager" "$package"; then
    log error "extra package $package: installing it with $manager failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  # Some names are an alias or a group: the package manager then installs something
  # with another name, and every link would try it again.
  if ! print_one_package_version "$manager" "$package" >/dev/null; then
    log error "extra package $package: $manager reported no error, but there is no installed package with this name; put the exact package name in [[packages]]"
    return 1
  fi
  log success "extra package $package: installed"
  FINISHED_WORK="${FINISHED_WORK:+$FINISHED_WORK, }$package"
}

# Asks for the sudo password when a package manager needs root to install packages.
# Once for all of them: without this, sudo would ask again for each package after it
# was refused.
#   $1: the package manager
#   $2: the packages that aren't installed yet, with commas between. Can be empty.
# Exit code: 1 when sudo isn't there or is refused, after saying so.
get_root_for_extra_packages() {
  local manager="$1" missing_packages="$2"
  if [[ -z $missing_packages || $DRY_RUN == true || $EUID -eq 0 ]]; then
    return 0
  fi
  # The other package managers run as the user.
  if ! list_has_word "pacman apt dnf" "$manager"; then
    return 0
  fi
  if command -v sudo >/dev/null 2>&1 &&
    ask_sudo_password_because "$missing_packages: extra packages to install with $manager"; then
    return 0
  fi
  log error "extra packages: $manager needs root, and sudo isn't installed or was refused; skipped: $missing_packages"
  return 1
}

# Installs every missing package in [[packages]], for the package managers of this
# machine. When one fails, the others are still installed.
# Sets: FAILED_EXTRA_PACKAGES.
install_extra_packages() {
  local manager package missing_packages
  local -a packages
  FAILED_EXTRA_PACKAGES=""
  for manager in $CONF_PACKAGE_MANAGERS; do
    read -r -a packages <<<"$(print_extra_packages "$manager")"
    if [[ ${#packages[@]} -eq 0 ]]; then
      continue
    fi
    if ! can_install_extra_packages_with "$manager"; then
      # The same dotyard.conf can have lines for other machines. Only say something
      # when this machine does have the package manager.
      if command -v "$manager" >/dev/null 2>&1; then
        log warn "[[packages]]: dotyard can't install extra packages with $manager here; skipped: ${packages[*]}"
      else
        log debug "[[packages]]: no $manager on this machine; skipped its packages"
      fi
      continue
    fi
    missing_packages="$(join_missing_packages "$manager" "${packages[*]}")"
    if ! get_root_for_extra_packages "$manager" "$missing_packages"; then
      FAILED_EXTRA_PACKAGES="${FAILED_EXTRA_PACKAGES:+$FAILED_EXTRA_PACKAGES, }$missing_packages"
      continue
    fi
    for package in "${packages[@]}"; do
      WORK_IN_PROGRESS="$package"
      if ! install_extra_package "$manager" "$package"; then
        FAILED_EXTRA_PACKAGES="${FAILED_EXTRA_PACKAGES:+$FAILED_EXTRA_PACKAGES, }$package"
      fi
    done
  done
  WORK_IN_PROGRESS=""
}
