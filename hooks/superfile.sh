#!/usr/bin/env bash
#
# dotyard hook for superfile (its command is spf), on Debian and Fedora.
# Runs after its links.
#
# Neither distro has a superfile package. Fedora gets it from the Terra repo,
# and dnf keeps it updated. Debian gets it from superfile's own installer,
# which "dotyard update" runs again when there is a newer release. Every
# other platform installs superfile from manifests/superfile.yml.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: debian fedora

set -euo pipefail

SUPERFILE_INSTALLER_URL=https://superfile.dev/install.sh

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

# Adds the Terra repo to dnf, once. This is Terra's own way to do it:
# https://developer.fyralabs.com/terra/installing
add_terra_repo() {
  if rpm -q terra-release >/dev/null 2>&1; then
    return 0
  fi
  # dnf fills in $releasever itself, so it stays in single quotes.
  # shellcheck disable=SC2016
  install_with_dnf --nogpgcheck --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' terra-release
  echo "superfile: added the Terra repo"
}

# Prints the tag of the latest release (v1.2.3), read from where GitHub's
# /releases/latest page redirects to. Prints nothing when GitHub can't be
# reached, so the caller decides whether that is an error.
print_latest_release_tag() {
  local release_url release_tag
  release_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/yorukot/superfile/releases/latest 2>/dev/null)" || return 0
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

# Runs superfile's installer. It is saved to a file first, not piped into
# bash: a download that breaks off stops here instead of running half a
# script. Argument 1: the version to install (1.2.3).
# Returns non-zero when the download fails, or when there is no spf after it:
# the installer itself also exits 0 when it fails.
run_superfile_installer() {
  local version_to_install="$1"
  # Not local: the EXIT trap still needs it after this function ends.
  installer_path="$(mktemp)"
  trap 'rm -f "$installer_path"' EXIT
  curl -fsSL -o "$installer_path" "$SUPERFILE_INSTALLER_URL" || return 1
  SPF_INSTALL_VERSION="$version_to_install" bash "$installer_path" || return 1
  # ~/.local/bin is where it goes without sudo, and may not be on PATH yet.
  command -v spf >/dev/null 2>&1 || [[ -x $HOME/.local/bin/spf ]]
}

# Installs superfile from the Terra repo. Used on Fedora.
install_superfile_with_dnf() {
  if [[ $dry_run == true ]]; then
    echo "dry run, would add the Terra repo and install superfile from it"
    return 0
  fi
  add_terra_repo
  install_with_dnf superfile
  echo "superfile: installed superfile (Terra)"
}

# Installs the latest superfile with its own installer. Used on Debian.
# Returns 1 when GitHub can't be reached or the installer fails.
install_superfile_with_installer() {
  local release_tag
  if ! command -v curl >/dev/null 2>&1; then
    echo "next: install superfile (needs curl): $SUPERFILE_INSTALLER_URL"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would run superfile's installer: $SUPERFILE_INSTALLER_URL"
    return 0
  fi
  # Given the version, the installer doesn't ask GitHub's API for it, which
  # refuses after too many requests from one address.
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "superfile: couldn't find the latest release on GitHub" >&2
    return 1
  fi
  echo "superfile: not installed, running its installer ($SUPERFILE_INSTALLER_URL)"
  if ! run_superfile_installer "${release_tag#v}"; then
    echo "superfile: its installer failed" >&2
    return 1
  fi
}

# Updates a superfile that its own installer put here. Problems are printed
# but never fail the update: the superfile already here still works.
update_superfile() {
  local installed_version release_tag installer_output

  if ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  # From the Terra repo: dnf updates it.
  if [[ $DOTYARD_PLATFORM == fedora ]] && rpm -q superfile >/dev/null 2>&1; then
    return 0
  fi

  installed_version="$(spf --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)" || installed_version=""
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "superfile: couldn't check GitHub for a newer release; skipped"
    return 0
  fi
  if [[ -n $installed_version ]] && is_up_to_date "$installed_version" "${release_tag#v}"; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would update superfile v${installed_version:-?} -> $release_tag (its installer)"
    return 0
  fi

  if ! installer_output="$(run_superfile_installer "${release_tag#v}" 2>&1)"; then
    printf '%s\n' "$installer_output"
    echo "superfile: couldn't install $release_tag; still on v${installed_version:-?}"
    return 0
  fi
  echo "superfile: updated v${installed_version:-?} -> $release_tag"
}

# manifests/superfile.yml covers the other platforms.
case "${DOTYARD_PLATFORM:-}" in
  debian | fedora) ;;
  *) exit 0 ;;
esac

if command -v spf >/dev/null 2>&1; then
  # Installed. Only "dotyard update" looks for a newer release.
  if [[ ${DOTYARD_COMMAND:-} == update ]]; then
    update_superfile
  fi
elif [[ $DOTYARD_PLATFORM == fedora ]]; then
  install_superfile_with_dnf
else
  install_superfile_with_installer
fi
