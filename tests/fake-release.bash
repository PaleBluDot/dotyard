# Makes pretend releases of dotyard for the fake machine. In
# fake-commands/, curl-for-dotyard-releases and gh serve them. Load this after fake-machine.bash.

# Where the curl install puts dotyard on the fake machine.
set_install_paths() {
  INSTALL_FOLDER="$FAKE_HOME/.local/share/dotyard"
  COMMAND_LINK="$FAKE_HOME/.local/bin/dotyard"
}

# Writes the dotyard that is being tested, with another version in it.
# Argument 1: the version. Argument 2: the file to write.
write_dotyard_with_version() {
  if [[ $TESTING_LAUNCHER == true ]]; then
    # The launcher is never released, so take the built file.
    "$PROJECT_FOLDER/scripts/build" --version "$1" --output "$2" >/dev/null
  else
    sed "s/^DOTYARD_VERSION=.*/DOTYARD_VERSION=\"$1\"/" "$FAKE_MACHINE/program/dotyard" >"$2"
    chmod 755 "$2"
  fi
}

# Makes a folder with everything a release archive holds.
# Argument 1: the version. Argument 2: the folder to make.
create_release_folder() {
  mkdir -p "$2"
  write_dotyard_with_version "$1" "$2/dotyard"
  cp -R "$PROJECT_FOLDER/manifests" "$PROJECT_FOLDER/hooks" "$2/"
  # The project can be mounted read-only; an install has to be removable.
  chmod -R u+w "$2"
}

# Prints the SHA-256 checksum of a file. macOS has shasum instead.
# Argument 1: the file.
print_sha256() {
  if command -v sha256sum >/dev/null; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

# Publishes a pretend release and makes it the latest one.
# Argument 1: the version.
publish_release() {
  local version="$1" release_folder="$FAKE_MACHINE/releases/v$1"
  mkdir -p "$release_folder"
  create_release_folder "$version" "$FAKE_MACHINE/unpacked/dotyard-$version"
  tar -czf "$release_folder/dotyard.tar.gz" -C "$FAKE_MACHINE/unpacked" "dotyard-$version"
  printf '%s  dotyard.tar.gz\n' "$(print_sha256 "$release_folder/dotyard.tar.gz")" >"$release_folder/SHA256SUMS"
  echo "$version" >"$FAKE_MACHINE/releases/latest"
}

# Installs a release without the installer, and lets the function dotyard run
# that one from now on.
# Argument 1: the version.
start_with_installed_release() {
  create_release_folder "$1" "$INSTALL_FOLDER"
  DOTYARD_PROGRAM="$INSTALL_FOLDER/dotyard"
}

# Puts the pretend GitHub CLI on the fake machine.
install_fake_gh() {
  ln -s "$TESTS_FOLDER/fake-commands/gh" "$FAKE_MACHINE/commands/gh"
}

# Checks which version is installed, by running it, and that the installer left
# no temporary folders behind.
# Argument 1: the version.
assert_installed_version() {
  assert_same_text "dotyard $1" "$(env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" "$TEST_BASH" "$INSTALL_FOLDER/dotyard" --version)"
  assert_same_text "dotyard" "$(ls "$(dirname "$INSTALL_FOLDER")")"
}
