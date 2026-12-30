#!/usr/bin/env bash
#
# dotyard hook for superfile (its command is spf), on Debian and Fedora.
# Runs after its links.
#
# Neither distro has a superfile package. Fedora gets it from the Terra repo,
# and dnf keeps it updated. Debian gets the latest GitHub release, checked
# against the checksums published with it, as ~/.local/bin/spf; "dotyard
# update" installs a newer one over it. Every other platform installs
# superfile from manifests/superfile.conf.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: debian fedora
# dry-run: yes

set -euo pipefail

SUPERFILE_RELEASES_URL=https://github.com/yorukot/superfile/releases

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
  release_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$SUPERFILE_RELEASES_URL/latest" 2>/dev/null)" || return 0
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

# Prints this machine's processor the way superfile's releases name it, or
# nothing when there is no release for it.
print_release_architecture() {
  case "$(uname -m)" in
    x86_64) echo amd64 ;;
    aarch64 | arm64) echo arm64 ;;
  esac
}

# Prints the version (1.2.3) of the spf program at path $1, or nothing when it
# doesn't run.
print_spf_version() {
  "$1" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true
}

# Downloads the archive of a release and checks it against the checksums
# published with that release.
# Arguments: 1 the release tag (v1.2.3), 2 the archive's name without .tar.gz,
# 3 the folder to put it in.
# Returns 1 with an error when a download fails or the checksum is wrong.
download_checked_archive() {
  local release_tag="$1" archive_name="$2.tar.gz" download_folder="$3"
  local checksums_name="superfile-$release_tag-checksums.txt"
  local expected_checksum downloaded_checksum
  if ! curl -fsSL -o "$download_folder/$archive_name" "$SUPERFILE_RELEASES_URL/download/$release_tag/$archive_name" ||
    ! curl -fsSL -o "$download_folder/$checksums_name" "$SUPERFILE_RELEASES_URL/download/$release_tag/$checksums_name"; then
    echo "superfile: couldn't download $release_tag" >&2
    return 1
  fi
  # Each line of the checksums file is "<checksum>  <file name>".
  expected_checksum="$(awk -v name="$archive_name" '$2 == name { print $1 }' "$download_folder/$checksums_name")"
  downloaded_checksum="$(sha256sum <"$download_folder/$archive_name" | cut -d' ' -f1)"
  if [[ -z $expected_checksum || $downloaded_checksum != "$expected_checksum" ]]; then
    echo "superfile: the checksum of $archive_name is wrong; didn't install it" >&2
    return 1
  fi
}

# Downloads a release and installs its spf program.
# Arguments: 1 the release tag (v1.2.3), 2 the path to install spf at.
# Returns 1 with an error when a step fails, or when the installed spf isn't
# that version.
install_superfile_release() {
  local release_tag="$1" spf_path="$2" archive_name installed_version
  local -a install_command=(install -m 755)
  archive_name="superfile-linux-$release_tag-$(print_release_architecture)"
  # Not local: the EXIT trap still needs it after this function ends.
  download_folder="$(mktemp -d)"
  trap 'rm -rf "$download_folder"' EXIT
  download_checked_archive "$release_tag" "$archive_name" "$download_folder" || return 1
  tar -xzf "$download_folder/$archive_name.tar.gz" -C "$download_folder" || return 1

  # superfile's own installer, which this hook used before, put spf in
  # /usr/local/bin. Only root can replace it there.
  if [[ ! -w $(dirname "$spf_path") ]]; then
    install_command=(sudo install -m 755)
  fi
  "${install_command[@]}" "$download_folder/dist/$archive_name/spf" "$spf_path" || return 1

  installed_version="$(print_spf_version "$spf_path")"
  if [[ $installed_version != "${release_tag#v}" ]]; then
    echo "superfile: installed $release_tag, but spf says it is ${installed_version:-no version at all}" >&2
    return 1
  fi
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

# Installs the latest release as ~/.local/bin/spf. Used on Debian.
# Returns 1 when GitHub can't be reached or the install fails.
install_latest_superfile() {
  local release_tag
  if [[ -z $(print_release_architecture) ]]; then
    echo "next: superfile has no release for $(uname -m): $SUPERFILE_RELEASES_URL"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "next: install superfile (needs curl): $SUPERFILE_RELEASES_URL/latest"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would install the latest superfile release as ~/.local/bin/spf"
    return 0
  fi
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "superfile: couldn't find the latest release on GitHub" >&2
    return 1
  fi
  mkdir -p "$HOME/.local/bin"
  install_superfile_release "$release_tag" "$HOME/.local/bin/spf"
  echo "superfile: installed $release_tag in ~/.local/bin/spf"
}

# Installs a newer release over a superfile that came from one. When GitHub
# can't be reached it only says so. Returns 1 when the install fails.
update_superfile() {
  local spf_path installed_version release_tag
  spf_path="$(command -v spf)"
  # Anywhere else, a package manager put it there (dnf, on Fedora) and
  # updates it.
  if [[ $spf_path != "$HOME/.local/bin/spf" && $spf_path != /usr/local/bin/spf ]]; then
    return 0
  fi
  if [[ -z $(print_release_architecture) ]] || ! command -v curl >/dev/null 2>&1; then
    return 0
  fi

  installed_version="$(print_spf_version "$spf_path")"
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "superfile: couldn't check GitHub for a newer release; skipped"
    return 0
  fi
  if [[ -n $installed_version ]] && is_up_to_date "$installed_version" "${release_tag#v}"; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would update superfile v${installed_version:-?} -> $release_tag"
    return 0
  fi
  install_superfile_release "$release_tag" "$spf_path"
  echo "superfile: updated v${installed_version:-?} -> $release_tag"
}

# manifests/superfile.conf covers the other platforms.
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
  install_latest_superfile
fi
