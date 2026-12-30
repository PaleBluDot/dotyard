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

# Says whether dotyard can install extra packages with a package manager on this
# machine: the system's own one, and yay on Arch.
#   $1: the package manager
can_install_extra_packages_with() {
  [[ $1 == "$PKG_MANAGER" ]] || [[ $1 == yay && $PKG_MANAGER == pacman ]]
}

# Installs one extra package when it is missing.
#   $1: the package manager
#   $2: the package
# Exit code: 1 when it failed, after saying so.
install_extra_package() {
  local manager="$1" package="$2" package_to_install="$2"
  # package-manager.sh gets a package with aur/ in front from the AUR.
  if [[ $manager == yay ]]; then
    package_to_install="aur/$package"
  fi
  if print_one_package_version "$package_to_install" >/dev/null; then
    log debug "extra package $package: already installed"
    return 0
  fi
  log info "extra package $package: not installed, installing it with $manager"
  if ! run_package_manager install "$package_to_install"; then
    log error "extra package $package: installing it with $manager failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    log success "extra package $package: installed"
  fi
}

# Installs every missing package in [[packages]], for the package managers of this
# machine. When one fails, the others are still installed.
# Sets: FAILED_EXTRA_PACKAGES.
install_extra_packages() {
  local manager package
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
    for package in "${packages[@]}"; do
      if ! install_extra_package "$manager" "$package"; then
        FAILED_EXTRA_PACKAGES="${FAILED_EXTRA_PACKAGES:+$FAILED_EXTRA_PACKAGES, }$package"
      fi
    done
  done
}
