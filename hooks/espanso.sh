#!/usr/bin/env bash
#
# dotyard hook for espanso, the text expander. Runs after its package and
# links. It does three things:
#
#   1. Installs espanso on Debian (latest GitHub release) and Fedora (Terra
#      repo), which have no package for it. "dotyard update" installs a newer
#      release on Debian; dnf does that on Fedora. Every other platform
#      installs it from manifests/espanso.conf.
#   2. Checks that espanso reads ~/.config/espanso, not an older folder.
#   3. Makes espanso start at boot, as a service: a systemd user service on
#      Linux, a LaunchAgent on macOS, a startup entry on Windows.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: all
# dry-run: yes

set -euo pipefail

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
  echo "espanso: added the Terra repo"
}

# Prints the tag of the latest release (v1.2.3), read from where GitHub's
# /releases/latest page redirects to. Prints nothing when GitHub can't be
# reached, so the caller decides whether that is an error.
print_latest_release_tag() {
  local release_url release_tag
  release_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/espanso/espanso/releases/latest 2>/dev/null)" || return 0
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

# Prints x11 or wayland: espanso has a separate build for each. Without a
# session to ask (over ssh), it is wayland, the default on Debian and Fedora.
print_session_type() {
  if [[ ${XDG_SESSION_TYPE:-} == x11 || ${XDG_SESSION_TYPE:-} == wayland ]]; then
    echo "$XDG_SESSION_TYPE"
  elif [[ -z ${WAYLAND_DISPLAY:-} && -n ${DISPLAY:-} ]]; then
    echo x11
  else
    echo wayland
  fi
}

# Restarts espanso when it is running, and ignores a failed restart.
restart_running_espanso() {
  if espanso status >/dev/null 2>&1; then
    espanso restart >/dev/null 2>&1 || true
  fi
}

# Downloads espanso's .deb and installs it with apt.
# Arguments: 1 the release tag (v1.2.3), 2 the session type (x11 or wayland).
# Returns 1 when a step fails.
install_espanso_deb() {
  local release_tag="$1" session_type="$2"
  local deb_name="espanso-debian-$session_type-amd64.deb"
  # Not local: the EXIT trap still needs it after this function ends.
  download_folder="$(mktemp -d)"
  trap 'rm -rf "$download_folder"' EXIT
  curl -fsSL -o "$download_folder/$deb_name" "https://github.com/espanso/espanso/releases/download/$release_tag/$deb_name" || return 1
  # apt reads the file as its own user, and warns when it can't.
  chmod 755 "$download_folder"
  chmod 644 "$download_folder/$deb_name"
  # The Wayland package runs setcap while it installs, and fails without it.
  if [[ $session_type == wayland ]] && ! command -v setcap >/dev/null 2>&1; then
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q libcap2-bin >/dev/null || return 1
  fi
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q "$download_folder/$deb_name" >/dev/null || return 1
}

# First install on Debian. Returns 1 when GitHub can't be reached or the
# install fails.
install_espanso_on_debian() {
  local release_tag session_type
  session_type="$(print_session_type)"
  if [[ $(uname -m) != x86_64 ]]; then
    echo "next: espanso has no Debian package for $(uname -m); build it: https://espanso.org/docs/install/linux/#compiling-from-sources"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "next: install espanso (needs curl): https://github.com/espanso/espanso/releases/latest"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would install the latest espanso release from github.com/espanso/espanso ($session_type)"
    return 0
  fi
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "espanso: couldn't find the latest release on GitHub" >&2
    return 1
  fi
  install_espanso_deb "$release_tag" "$session_type"
  echo "espanso: installed $release_tag ($session_type)"
}

# First install on Fedora, from the Terra repo.
install_espanso_on_fedora() {
  local session_type
  session_type="$(print_session_type)"
  if [[ $dry_run == true ]]; then
    echo "dry run, would add the Terra repo and install espanso-$session_type from it"
    return 0
  fi
  add_terra_repo
  install_with_dnf "espanso-$session_type" libcap
  echo "espanso: installed espanso-$session_type (Terra)"
}

# Gives Fedora's Wayland build the permission it needs to read the keyboard,
# when it doesn't have it.
allow_reading_keyboard_on_fedora() {
  local espanso_path
  # The X11 build doesn't need it.
  if ! rpm -q espanso-wayland >/dev/null 2>&1; then
    return 0
  fi
  espanso_path="$(command -v espanso)"
  if [[ $(getcap "$espanso_path" 2>/dev/null) == *cap_dac_override* ]]; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would let espanso read the keyboard (setcap)"
    return 0
  fi
  # libcap brings getcap and setcap.
  if ! command -v setcap >/dev/null 2>&1; then
    install_with_dnf libcap
  fi
  sudo setcap cap_dac_override+p "$espanso_path"
  echo "espanso: allowed it to read the keyboard"
}

# Installs a newer release over espanso's .deb, on Debian. Problems are
# printed but never fail the update: the espanso already here still works.
update_espanso_on_debian() {
  local installed_version="" session_type release_tag
  if [[ $(uname -m) != x86_64 ]] || ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  # Update the build that is installed, whatever this session is.
  for session_type in wayland x11; do
    installed_version="$(dpkg-query -W -f='${Version}' "espanso-$session_type" 2>/dev/null)" || installed_version=""
    if [[ -n $installed_version ]]; then
      break
    fi
  done
  if [[ -z $installed_version ]]; then
    return 0
  fi
  # 2.3.0-1 becomes v2.3.0, like the release tags.
  installed_version="v${installed_version%-*}"

  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "espanso: couldn't check GitHub for a newer release; skipped"
    return 0
  fi
  if is_up_to_date "$installed_version" "$release_tag"; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would update espanso $installed_version -> $release_tag"
    return 0
  fi
  if ! install_espanso_deb "$release_tag" "$session_type"; then
    echo "espanso: couldn't install $release_tag; still on $installed_version"
    return 0
  fi
  restart_running_espanso
  echo "espanso: updated $installed_version -> $release_tag"
}

# Prints folder $1 with its links followed, or $1 itself when it isn't there.
print_physical_folder() {
  (cd -P "$1" 2>/dev/null && pwd -P) || echo "$1"
}

# espanso takes the first folder that exists of ~/.espanso, ~/.config/espanso
# and the OS default. Returns 1 with an error when that isn't
# ~/.config/espanso, because the linked config would be ignored.
check_espanso_reads_linked_config() {
  local config_folder
  if ! config_folder="$(espanso path config 2>/dev/null)" || [[ -z $config_folder ]]; then
    echo "espanso: can't find its config folder (espanso path config fails); check ~/.espanso and ~/.config/espanso" >&2
    return 1
  fi
  if [[ $(print_physical_folder "$config_folder") != "$(print_physical_folder "$HOME/.config/espanso")" ]]; then
    echo "espanso: it reads $config_folder, not ~/.config/espanso (the repo's config): move $config_folder out of the way, then run: dotyard link espanso" >&2
    return 1
  fi
}

# Starts espanso's service, when it is registered but not running.
start_espanso_service() {
  if espanso status >/dev/null 2>&1; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would start the espanso service"
    return 0
  fi
  espanso service start >/dev/null
  echo "espanso: started the service"
}

# Registers espanso as a service, so it starts at boot, and runs it as one.
# Returns 1 when espanso can't register it.
register_espanso_service() {
  local register_output
  if [[ $dry_run == true ]]; then
    echo "dry run, would register espanso as a service (starts at boot) and start it"
    return 0
  fi
  # The output (systemd's "Created symlink ...") only matters on a failure.
  if ! register_output="$(espanso service register 2>&1)"; then
    printf '%s\n' "$register_output" >&2
    return 1
  fi
  # Already running by hand: restart it as the service.
  if espanso status >/dev/null 2>&1; then
    espanso restart >/dev/null
  else
    espanso service start >/dev/null
  fi
  echo "espanso: registered as a service; it starts at boot now"
  if [[ ${DOTYARD_PLATFORM:-} == mac ]]; then
    echo "next: allow espanso in System Settings > Privacy & Security > Accessibility (it can't type without it)"
  fi
}

# 1. Install or update it.
if ! command -v espanso >/dev/null 2>&1; then
  case "${DOTYARD_PLATFORM:-}" in
    debian) install_espanso_on_debian ;;
    fedora) install_espanso_on_fedora ;;
    *) echo "next: install espanso: https://espanso.org/install/" ;;
  esac
  # Still not here (a dry run, or a "next:" line): nothing to set up yet.
  if ! command -v espanso >/dev/null 2>&1; then
    exit 0
  fi
elif [[ ${DOTYARD_COMMAND:-} == update && ${DOTYARD_PLATFORM:-} == debian ]]; then
  update_espanso_on_debian
fi
# Checked on every run, not only after an install: an earlier run may have
# stopped before this.
if [[ ${DOTYARD_PLATFORM:-} == fedora ]]; then
  allow_reading_keyboard_on_fedora
fi

# 2. Check its config. Look for the folder before asking espanso, which would
# make an empty ~/.config/espanso in the link's place.
if [[ ! -e $HOME/.espanso && ! -d $HOME/.config/espanso/config ]]; then
  echo "next: espanso has no config yet; run: dotyard link espanso"
  exit 0
fi
check_espanso_reads_linked_config

# 3. The service. On Linux it needs a systemd user session, which a container
# or "su" doesn't have.
case "${DOTYARD_PLATFORM:-}" in
  arch | debian | fedora)
    if ! systemctl --user show-environment >/dev/null 2>&1; then
      echo "next: no systemd user session here; from your desktop session run: espanso service register && espanso start"
      exit 0
    fi
    ;;
esac
if espanso service check >/dev/null 2>&1; then
  start_espanso_service
else
  register_espanso_service
fi
