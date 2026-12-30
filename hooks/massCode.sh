#!/usr/bin/env bash
#
# dotyard hook for massCode, on Debian and Fedora. Runs after its links.
#
# Neither distro has a massCode package, so this installs the latest AppImage
# from GitHub as ~/.local/bin/masscode, plus the FUSE library AppImages need.
# massCode updates itself; "dotyard update" also installs a newer release
# over it. Every other platform installs it from manifests/massCode.conf.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: debian fedora
# dry-run: yes

set -euo pipefail

MASSCODE_APPIMAGE="$HOME/.local/bin/masscode"
# Holds the installed release tag, for "dotyard update" to compare: the
# AppImage can't tell its version without opening its window.
INSTALLED_VERSIONS_FOLDER="${XDG_STATE_HOME:-$HOME/.local/state}/dotyard/versions"

# --dry-run: say what would happen, change nothing, never call sudo.
dry_run=false
for argument in "$@"; do
  if [[ $argument == --dry-run ]]; then
    dry_run=true
  fi
done

# Installs packages with dnf, quietly: dnf prints its progress even with -q,
# so its output is kept and shown only when the install fails.
# Arguments: what to pass to "dnf install". Returns 1 when dnf fails.
install_with_dnf() {
  local dnf_output
  if ! dnf_output="$(sudo dnf install -y -q "$@" 2>&1)"; then
    printf '%s\n' "$dnf_output" >&2
    return 1
  fi
}

# Prints the tag of the latest release (v1.2.3), read from where GitHub's
# /releases/latest page redirects to. Prints nothing when GitHub can't be
# reached, so the caller decides whether that is an error.
print_latest_release_tag() {
  local release_url release_tag
  release_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/massCodeIO/massCode/releases/latest 2>/dev/null)" || return 0
  release_tag="${release_url##*/}"
  if [[ $release_tag == v* ]]; then
    echo "$release_tag"
  fi
}

# True (exit 0) when installed version $1 is the same as release $2, or newer.
is_up_to_date() {
  local installed_version="$1" latest_version="$2" newest_version
  newest_version="$(printf '%s\n' "$installed_version" "$latest_version" | sort -V | tail -n 1)"
  [[ $newest_version == "$installed_version" ]]
}

# Downloads the AppImage of release $1 (v1.2.3), installs it and remembers its
# tag. Returns 1 when the download or the copy fails.
install_masscode_release() {
  local release_tag="$1"
  # Not local: the EXIT trap still needs it after this function ends.
  downloaded_appimage="$(mktemp)"
  trap 'rm -f "$downloaded_appimage"' EXIT
  curl -fsSL -o "$downloaded_appimage" "https://github.com/massCodeIO/massCode/releases/download/$release_tag/massCode-${release_tag#v}.AppImage" || return 1
  mkdir -p "$HOME/.local/bin" "$INSTALLED_VERSIONS_FOLDER"
  install -m 755 "$downloaded_appimage" "$MASSCODE_APPIMAGE" || return 1
  echo "$release_tag" >"$INSTALLED_VERSIONS_FOLDER/masscode"
}

# Installs FUSE 2, which AppImages run through, when it is missing.
install_fuse_library() {
  if [[ $(/sbin/ldconfig -p 2>/dev/null) == *libfuse.so.2* ]]; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would install FUSE 2 (AppImages need it)"
    return 0
  fi
  if [[ $DOTYARD_PLATFORM == debian ]]; then
    # Newer Debian and Ubuntu call it libfuse2t64, older ones libfuse2.
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q libfuse2t64 >/dev/null 2>&1 ||
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q libfuse2 >/dev/null
  else
    install_with_dnf fuse-libs
  fi
  echo "massCode: installed FUSE 2 (AppImages need it)"
}

# First install. Returns 1 when GitHub can't be reached or the download fails.
install_masscode() {
  local release_tag
  if ! command -v curl >/dev/null 2>&1; then
    echo "next: install massCode (needs curl): https://github.com/massCodeIO/massCode/releases/latest"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would install the latest massCode AppImage as ~/.local/bin/masscode"
    return 0
  fi
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "massCode: couldn't find the latest release on GitHub" >&2
    return 1
  fi
  install_masscode_release "$release_tag"
  echo "massCode: installed $release_tag in ~/.local/bin/masscode"
}

# Installs a newer release over the AppImage. Problems are printed but never
# fail the update: the massCode already here still works.
update_masscode() {
  local installed_tag release_tag
  if ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  # No tag remembered: the latest release goes over it once.
  installed_tag="$(cat "$INSTALLED_VERSIONS_FOLDER/masscode" 2>/dev/null)" || installed_tag=""
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "massCode: couldn't check GitHub for a newer release; skipped"
    return 0
  fi
  if [[ -n $installed_tag ]] && is_up_to_date "$installed_tag" "$release_tag"; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would update massCode ${installed_tag:-(version unknown)} -> $release_tag"
    return 0
  fi
  if ! install_masscode_release "$release_tag"; then
    echo "massCode: couldn't install $release_tag; still on ${installed_tag:-the old one}"
    return 0
  fi
  echo "massCode: updated ${installed_tag:-(version unknown)} -> $release_tag"
}

# manifests/massCode.conf covers the other platforms.
case "${DOTYARD_PLATFORM:-}" in
  debian | fedora) ;;
  *) exit 0 ;;
esac

if [[ $(uname -m) != x86_64 ]]; then
  if ! command -v masscode >/dev/null 2>&1 && [[ ! -x $MASSCODE_APPIMAGE ]]; then
    echo "next: massCode has no Linux AppImage for $(uname -m): https://masscode.io"
  fi
  exit 0
fi

if [[ -x $MASSCODE_APPIMAGE ]]; then
  # Installed by this hook. Only "dotyard update" looks for a newer release.
  if [[ ${DOTYARD_COMMAND:-} == update ]]; then
    update_masscode
  fi
elif ! command -v masscode >/dev/null 2>&1; then
  install_masscode
fi
# Checked on every run, not only after an install: an earlier run may have
# stopped between the AppImage and this library.
if [[ -x $MASSCODE_APPIMAGE ]]; then
  install_fuse_library
fi
