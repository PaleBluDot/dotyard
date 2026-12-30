#!/usr/bin/env bash
#
# dotyard hook for Warp, on Debian and Fedora. Runs after its links.
#
# Neither distro has a Warp package, so this adds Warp's own apt or dnf repo
# (signed with Warp's key) and installs warp-terminal from it. After that,
# Warp is updated together with the system. Every other platform installs
# Warp from manifests/warp.conf.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: debian fedora
# dry-run: yes

set -euo pipefail

WARP_KEY_URL=https://releases.warp.dev/linux/keys/warp.asc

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

# Adds Warp's apt repo and its key where they are missing, then installs
# warp-terminal. Used on Debian and Ubuntu.
install_warp_with_apt() {
  local keyring_path=/etc/apt/keyrings/warpdotdev.gpg
  local repo_list_path=/etc/apt/sources.list.d/warpdotdev.list

  if [[ $dry_run == true ]]; then
    echo "dry run, would add Warp's apt repo ($repo_list_path) and install warp-terminal"
    return 0
  fi

  if [[ ! -f $keyring_path ]]; then
    # gpg turns the key from text into the binary form apt reads.
    if ! command -v gpg >/dev/null 2>&1; then
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q gpg >/dev/null
    fi
    # Not local: the EXIT trap still needs it after this function ends.
    downloaded_keyring="$(mktemp)"
    trap 'rm -f "$downloaded_keyring"' EXIT
    curl -fsSL "$WARP_KEY_URL" | gpg --dearmor >"$downloaded_keyring"
    sudo install -D -o root -g root -m 644 "$downloaded_keyring" "$keyring_path"
  fi

  if [[ ! -f $repo_list_path ]]; then
    echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring_path] https://releases.warp.dev/linux/deb stable main" |
      sudo tee "$repo_list_path" >/dev/null
    echo "warp: added Warp's apt repo ($repo_list_path)"
  fi

  sudo apt-get update -qq >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q warp-terminal >/dev/null
  echo "warp: installed warp-terminal"
}

# Adds Warp's dnf repo and its key where they are missing, then installs
# warp-terminal. Used on Fedora.
install_warp_with_dnf() {
  local repo_file_path=/etc/yum.repos.d/warpdotdev.repo

  if [[ $dry_run == true ]]; then
    echo "dry run, would add Warp's dnf repo ($repo_file_path) and install warp-terminal"
    return 0
  fi

  if [[ ! -f $repo_file_path ]]; then
    sudo rpm --import "$WARP_KEY_URL"
    printf '%s\n' "[warpdotdev]" "name=warpdotdev" \
      "baseurl=https://releases.warp.dev/linux/rpm/stable" \
      "enabled=1" "gpgcheck=1" "gpgkey=$WARP_KEY_URL" | sudo tee "$repo_file_path" >/dev/null
    echo "warp: added Warp's dnf repo ($repo_file_path)"
  fi

  install_with_dnf warp-terminal
  echo "warp: installed warp-terminal"
}

# manifests/warp.conf covers the other platforms.
case "${DOTYARD_PLATFORM:-}" in
  debian | fedora) ;;
  *) exit 0 ;;
esac

# Already installed: the system's own updates keep it current.
if command -v warp-terminal >/dev/null 2>&1; then
  exit 0
fi
if ! command -v curl >/dev/null 2>&1; then
  echo "next: install Warp (needs curl): https://www.warp.dev/download"
  exit 0
fi

if [[ $DOTYARD_PLATFORM == debian ]]; then
  install_warp_with_apt
else
  install_warp_with_dnf
fi
