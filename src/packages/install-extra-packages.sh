# Installs the packages in [[packages]] of dotyard.conf: the ones that aren't a tool
# with a config.
#
# They are only ever installed. unlink and wipe leave them alone.

# Prints the packages in [[packages]] for one package manager, one per line.
#   $1: the package manager
list_extra_packages() {
  local wanted_manager="$1" manager package
  load_machine_config
  while read -r manager package; do
    if [[ $manager == "$wanted_manager" ]]; then
      echo "$package"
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
# Exit code: 1 when one of them failed.
install_extra_packages() {
  local manager packages package exit_code=0
  for manager in $CONF_PACKAGE_MANAGERS; do
    packages="$(list_extra_packages "$manager")"
    if [[ -z $packages ]]; then
      continue
    fi
    if ! can_install_extra_packages_with "$manager"; then
      # The same dotyard.conf can have lines for other machines. Only say something
      # when this machine does have the package manager.
      if command -v "$manager" >/dev/null 2>&1; then
        log warn "[[packages]]: dotyard can't install extra packages with $manager here; skipped: ${packages//$'\n'/ }"
      else
        log debug "[[packages]]: no $manager on this machine; skipped its packages"
      fi
      continue
    fi
    # Not quoted on purpose: one word for each package.
    for package in $packages; do
      install_extra_package "$manager" "$package" || exit_code=1
    done
  done
  return "$exit_code"
}
