# Installs the programs dotyard itself needs, such as git and yq.
#
# Used by dotyard doctor and by the first install.

# Package name of a prerequisite on this OS. Prints nothing (and the
# reason on stderr via log) when there's no native package for it.
print_prerequisite_package() {
  local tool="$1"
  # In the script, not manifest.yml: yq is needed to read the config, and
  # git to clone the repo it lives in.
  case "$tool:$PKG_MANAGER" in
    git:winget)  echo "Git.Git" ;;
    git:*)       echo "git" ;;
    yq:pacman)   echo "go-yq" ;;
    yq:dnf)      echo "yq" ;;
    yq:brew)     echo "yq" ;;
    yq:winget)   echo "MikeFarah.yq" ;;
    # yq:apt has no package: apt's yq is the Python one (see install_yq_from_github).
  esac
}

# Debian/Ubuntu: apt's yq is the Python one, so get mikefarah/yq from its
# GitHub release into ~/.local/bin, checking the published SHA-256 first.
# The one exception to "native package managers only" (decided 2026-10-12).
install_yq_from_github() {
  local arch tag base tmp pos expected actual
  case "$(uname -m)" in
    x86_64)          arch="amd64" ;;
    aarch64 | arm64) arch="arm64" ;;
    armv7l)          arch="arm" ;;
    i?86)            arch="386" ;;
    *)
      log error "yq: no release binary for $(uname -m); install mikefarah/yq by hand"
      return 1
      ;;
  esac
  if ! command -v curl >/dev/null 2>&1; then
    install_packages curl || return 1
    hash -r
  fi
  SOMETHING_CHANGED=true
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would download yq_linux_$arch from https://github.com/mikefarah/yq/releases/latest into ~/.local/bin, after checking its SHA-256"
    return 0
  fi

  # Pin one release: "latest" redirects to .../tag/vX.Y.Z.
  if ! tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/mikefarah/yq/releases/latest)"; then
    log error "yq: couldn't reach GitHub to find the latest release"
    return 1
  fi
  tag="${tag##*/}"
  base="https://github.com/mikefarah/yq/releases/download/$tag"
  tmp="$(mktemp -d)"
  log info "yq: downloading $tag (yq_linux_$arch) from GitHub"
  if ! curl -fsSL -o "$tmp/yq" "$base/yq_linux_$arch" ||
    ! curl -fsSL -o "$tmp/checksums" "$base/checksums" ||
    ! curl -fsSL -o "$tmp/order" "$base/checksums_hashes_order"; then
    log error "yq: download failed"
    rm -rf "$tmp"
    return 1
  fi

  # checksums: "<file> <hash> <hash> ..." in the order that
  # checksums_hashes_order lists; field 1 is the file name.
  pos="$(grep -n -x 'SHA-256' "$tmp/order" | cut -d: -f1)"
  expected="$(awk -v file="yq_linux_$arch" -v n="$((${pos:-0} + 1))" '$1 == file { print $n }' "$tmp/checksums")"
  actual="$(sha256sum "$tmp/yq" | cut -d' ' -f1)"
  if [[ -z $expected || $expected != "$actual" ]]; then
    log error "yq: SHA-256 doesn't match (expected ${expected:-none}, got $actual); not installing it"
    rm -rf "$tmp"
    return 1
  fi
  log success "yq: SHA-256 matches ($actual)"

  mkdir -p "$HOME/.local/bin"
  mv "$tmp/yq" "$HOME/.local/bin/yq"
  chmod 755 "$HOME/.local/bin/yq"
  rm -rf "$tmp"
  log success "yq: installed $tag to ~/.local/bin/yq"
}

# Install a missing prerequisite, then look for it again.
install_prerequisite() {
  local tool="$1" package
  if [[ $tool == yq && $PKG_MANAGER == apt ]]; then
    log info "yq: not installed; apt's yq is a different tool, so getting it from GitHub"
    install_yq_from_github || return 1
    hash -r
    return 0
  fi
  package="$(print_prerequisite_package "$tool")"
  if [[ -z $package ]]; then
    return 1
  fi
  log info "$tool: not installed, installing package $package"
  if ! install_packages "$package"; then
    log error "$tool: installing $package failed"
    return 1
  fi
  # hash -r forgets remembered command locations, so the new one is found.
  hash -r
}
