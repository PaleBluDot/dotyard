# Installs the one program that dotyard itself needs: git. dotyard doctor fix uses it.

# Installs git with the system's package manager. Its package isn't in a manifest,
# because dotyard needs git before it can work with tools.
# Exit code: 1 when it failed.
install_git() {
  local package=git
  if [[ $PKG_MANAGER == winget ]]; then
    package="Git.Git"
  fi
  if ! run_package_manager install "$PKG_MANAGER" "$package"; then
    log error "git: installing $package failed"
    return 1
  fi
  # Bash remembers where commands are. Forget that, to find the new one.
  hash -r
}
