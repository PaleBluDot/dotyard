# Installs the programs dotyard itself needs: git and yq.
#
# Used by dotyard doctor and by the first install.

# Prints the package of a program dotyard needs. Nothing when there is none.
# These names aren't in a manifest, because dotyard needs both programs before it
# can work with tools.
#   $1: git or yq
print_prerequisite_package() {
  case "$1:$PKG_MANAGER" in
    git:winget) echo "Git.Git" ;;
    git:*) echo "git" ;;
    yq:pacman) echo "go-yq" ;;
    yq:dnf) echo "yq" ;;
    yq:brew) echo "yq" ;;
    yq:winget) echo "MikeFarah.yq" ;;
    # Not on apt: its yq is a different program. See install_yq_from_github.
  esac
}

# Prints the name of the yq download for this machine's processor. Nothing when
# there is none.
print_yq_download_name() {
  case "$(uname -m)" in
    x86_64) echo "yq_linux_amd64" ;;
    aarch64 | arm64) echo "yq_linux_arm64" ;;
    armv7l) echo "yq_linux_arm" ;;
    i?86) echo "yq_linux_386" ;;
  esac
}

# Prints the SHA-256 that a yq download must have, from the two files yq
# publishes for that. "checksums" has a line for each download: its name, then
# many kinds of checksum. "checksums_hashes_order" says in which order they are.
#   $1: the folder with both files
#   $2: the name of the download
print_expected_yq_checksum() {
  local download_folder="$1" download_name="$2" sha256_position
  sha256_position="$(grep -n -x 'SHA-256' "$download_folder/checksums_hashes_order" | cut -d: -f1)"
  # One further, because the first field on the line is the name.
  awk -v name="$download_name" -v field="$((${sha256_position:-0} + 1))" \
    '$1 == name { print $field }' "$download_folder/checksums"
}

# Installs yq on Debian and Ubuntu, into ~/.local/bin. Their package called yq
# is a different program, so this gets mikefarah's yq from GitHub and checks its
# SHA-256. Everything else dotyard installs comes from the package manager.
# Exit code: 1 when it failed.
install_yq_from_github() {
  local download_name version download_folder exit_code=0
  download_name="$(print_yq_download_name)"
  if [[ -z $download_name ]]; then
    log error "yq: no release binary for $(uname -m); install mikefarah/yq by hand"
    return 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    run_package_manager install "$PKG_MANAGER" curl || return 1
    hash -r
  fi
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would download $download_name from https://github.com/mikefarah/yq/releases/latest into ~/.local/bin, after checking its SHA-256"
    return 0
  fi

  # "latest" leads to a page that ends in the version: .../tag/v4.55.1. The
  # downloads below then all come from that version.
  if ! version="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/mikefarah/yq/releases/latest)"; then
    log error "yq: couldn't reach GitHub to find the latest release"
    return 1
  fi
  version="${version##*/}"

  download_folder="$(mktemp -d)"
  download_and_place_yq "$download_name" "$version" "$download_folder" || exit_code=1
  rm -rf "$download_folder"
  return "$exit_code"
}

# Downloads yq, checks it, and moves it to ~/.local/bin.
#   $1: the name of the download
#   $2: the version, such as v4.55.1
#   $3: an empty folder to download to
# Exit code: 1 when it failed. Nothing is installed then.
download_and_place_yq() {
  local download_name="$1" version="$2" download_folder="$3"
  local release_url="https://github.com/mikefarah/yq/releases/download/$2"
  local expected_checksum actual_checksum
  log info "yq: downloading $version ($download_name) from GitHub"
  if ! curl -fsSL -o "$download_folder/yq" "$release_url/$download_name" ||
    ! curl -fsSL -o "$download_folder/checksums" "$release_url/checksums" ||
    ! curl -fsSL -o "$download_folder/checksums_hashes_order" "$release_url/checksums_hashes_order"; then
    log error "yq: download failed"
    return 1
  fi

  expected_checksum="$(print_expected_yq_checksum "$download_folder" "$download_name")"
  actual_checksum="$(calculate_sha256 <"$download_folder/yq")"
  if [[ -z $expected_checksum || $expected_checksum != "$actual_checksum" ]]; then
    log error "yq: SHA-256 doesn't match (expected ${expected_checksum:-none}, got $actual_checksum); not installing it"
    return 1
  fi
  log success "yq: SHA-256 matches ($actual_checksum)"

  mkdir -p "$HOME/.local/bin" || return 1
  mv "$download_folder/yq" "$HOME/.local/bin/yq" || return 1
  chmod 755 "$HOME/.local/bin/yq" || return 1
  log success "yq: installed $version to ~/.local/bin/yq"
}

# Installs a missing program that dotyard needs.
#   $1: git or yq
# Exit code: 1 when it failed or there is no package for it.
install_prerequisite() {
  local program="$1" package
  if [[ $program == yq && $PKG_MANAGER == apt ]]; then
    log info "yq: not installed; apt's yq is a different tool, so getting it from GitHub"
    install_yq_from_github || return 1
  else
    package="$(print_prerequisite_package "$program")"
    if [[ -z $package ]]; then
      return 1
    fi
    log info "$program: not installed, installing package $package"
    if ! run_package_manager install "$PKG_MANAGER" "$package"; then
      log error "$program: installing $package failed"
      return 1
    fi
  fi
  # Bash remembers where commands are. Forget that, to find the new one.
  hash -r
}
