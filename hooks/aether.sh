#!/usr/bin/env bash
#
# dotyard hook for Aether, the theme editor for Omarchy. Linux only. Runs
# after its package. It does two things:
#
#   1. Installs the latest GitHub release where Aether has no package
#      (everywhere but Arch). "dotyard update" installs a newer one over it.
#   2. Keeps Aether's files the same in the dotfiles repo (config/aether) and
#      in ~/.config/aether. They can't be links, because Aether writes full
#      paths into them. The repo's copies hold paths that fit every machine
#      ("config/..." and "~/..."), and the copies in ~/.config/aether hold
#      this machine's full paths.
#
# Files copied into the repo are for you to commit.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: linux

set -euo pipefail

AETHER_BINARY="$HOME/.local/bin/aether"
AETHER_FOLDER="$HOME/.config/aether"
BLUEPRINTS_FOLDER="$AETHER_FOLDER/blueprints"
DOTFILES_REPO="${DOTYARD_REPO:-}"
REPO_AETHER_FOLDER="$DOTFILES_REPO/config/aether"
STATE_FOLDER="${XDG_STATE_HOME:-$HOME/.local/state}/dotyard"
# Holds the installed release tag, for "dotyard update" to compare: the
# binary can't tell its version without opening its window.
INSTALLED_TAG_FILE="$STATE_FOLDER/versions/aether"
# Holds settings.json and favorites.json as they were after the last run, to
# tell which side changed since.
LAST_SYNCED_FOLDER="$STATE_FOLDER/aether"

# --dry-run: say what would happen, change nothing, never call sudo.
dry_run=false
for argument in "$@"; do
  if [[ $argument == --dry-run ]]; then
    dry_run=true
  fi
done

# ─── 1. Install and update ───────────────────────────────────────────────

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
  release_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/omacom/aether/releases/latest 2>/dev/null)" || return 0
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

# Prints this machine's processor the way Aether's releases name it, or
# nothing when there is no release for it.
print_release_architecture() {
  case "$(uname -m)" in
    x86_64) echo amd64 ;;
    aarch64 | arm64) echo arm64 ;;
  esac
}

# Prints the libraries the Aether binary needs and can't find, on one line.
print_missing_libraries() {
  ldd "$AETHER_BINARY" 2>/dev/null | awk '/not found/ { printf "%s ", $1 }'
}

# Downloads the binary of release $1 (v1.2.3), installs it in ~/.local/bin and
# remembers its tag. Returns 1 when a step fails.
install_aether_release() {
  local release_tag="$1" release_file_name
  release_file_name="aether-linux-$(print_release_architecture)"
  # Not local: the EXIT trap still needs it after this function ends.
  downloaded_binary="$(mktemp)"
  trap 'rm -f "$downloaded_binary"' EXIT
  curl -fsSL -o "$downloaded_binary" "https://github.com/omacom/aether/releases/download/$release_tag/$release_file_name" || return 1
  mkdir -p "$HOME/.local/bin" "$STATE_FOLDER/versions"
  install -m 755 "$downloaded_binary" "$AETHER_BINARY" || return 1
  echo "$release_tag" >"$INSTALLED_TAG_FILE"
}

# Installs the libraries the Aether binary needs (GTK 4 and WebKitGTK 6.0)
# when they are missing. With another package manager than apt or dnf, or when
# some are still missing after that, it prints a next step.
install_missing_libraries() {
  if [[ -z $(print_missing_libraries) ]]; then
    return 0
  fi
  case "${PKG_MANAGER:-}" in
    apt)
      sudo apt-get update -qq >/dev/null
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q libgtk-4-1 libwebkitgtk-6.0-4 >/dev/null
      ;;
    dnf) install_with_dnf gtk4 webkitgtk6.0 ;;
  esac
  if [[ -n $(print_missing_libraries) ]]; then
    echo "next: Aether needs GTK 4 and WebKitGTK 6.0; these libraries are missing: $(print_missing_libraries)"
  fi
}

# First install. Returns 1 when GitHub can't be reached or the install fails.
install_aether() {
  local release_tag
  if [[ -z $(print_release_architecture) ]]; then
    echo "next: Aether has no release for $(uname -m); build it: https://github.com/omacom/aether#build-from-source"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "next: install Aether (needs curl): https://github.com/omacom/aether/releases/latest"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would install the latest Aether release from github.com/omacom/aether"
    return 0
  fi
  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "aether: couldn't find the latest release on GitHub" >&2
    return 1
  fi

  install_aether_release "$release_tag"
  echo "aether: installed $release_tag in ~/.local/bin/aether"
  install_missing_libraries
}

# Installs a newer release over the one this hook installed. Problems are
# printed but never fail the update: the Aether already here still works.
update_aether() {
  local installed_tag release_tag
  # No binary in ~/.local/bin: Aether came from somewhere else.
  if [[ ! -x $AETHER_BINARY || -z $(print_release_architecture) ]] || ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  # No tag remembered: the latest release goes over it once.
  installed_tag="$(cat "$INSTALLED_TAG_FILE" 2>/dev/null)" || installed_tag=""

  release_tag="$(print_latest_release_tag)"
  if [[ -z $release_tag ]]; then
    echo "aether: couldn't check GitHub for a newer release; skipped"
    return 0
  fi
  if [[ -n $installed_tag ]] && is_up_to_date "$installed_tag" "$release_tag"; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would update aether ${installed_tag:-(version unknown)} -> $release_tag"
    return 0
  fi
  if ! install_aether_release "$release_tag"; then
    echo "aether: couldn't install $release_tag; still on ${installed_tag:-the old one}"
    return 0
  fi
  echo "aether: updated ${installed_tag:-(version unknown)} -> $release_tag"
  install_missing_libraries # a newer release can need other ones
}

# ─── 2. Aether's files, in the repo and on this machine ──────────────────

# Prints folder $1 with its links followed, or $1 itself when it isn't there.
print_physical_folder() {
  (cd -P "$1" 2>/dev/null && pwd -P) || echo "$1"
}

# Prints the repo's file $1 with this machine's full paths in it.
print_with_machine_paths() {
  sed -e "s|\"config/|\"$DOTFILES_REPO/config/|g" -e "s|\"~/|\"$HOME/|g" "$1"
}

# Prints this machine's file $1 with paths that fit every machine: "config/..."
# for the repo's files, "~/..." for others in the home folder. Paths in
# ~/.config/omarchy become "config/omarchy/..." when that is the repo's folder.
print_with_portable_paths() {
  local omarchy_folder="$DOTFILES_REPO/config/omarchy"
  if [[ -d $omarchy_folder && $HOME/.config/omarchy -ef $omarchy_folder ]]; then
    omarchy_folder="$HOME/.config/omarchy"
  fi
  sed -e "s|\"$DOTFILES_REPO/config/|\"config/|g" -e "s|\"$omarchy_folder/|\"config/omarchy/|g" -e "s|\"$HOME/|\"~/|g" "$1"
}

# Writes the repo's file $1 as this machine's file $2, with full paths. It is
# written next to it first, so Aether never reads half a file.
write_machine_file() {
  local repo_file="$1" machine_file="$2"
  mkdir -p "$(dirname "$machine_file")"
  print_with_machine_paths "$repo_file" >"$machine_file.new"
  mv -f "$machine_file.new" "$machine_file"
}

# ~/.config/aether may be a link to the repo's config/aether, and the copies
# would then land in the repo. Makes it a real folder. A dry run only says so
# and ends the hook, because nothing after it can be checked yet.
replace_folder_link() {
  if [[ ! -L $AETHER_FOLDER || ! $AETHER_FOLDER -ef $REPO_AETHER_FOLDER ]]; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would replace the link ~/.config/aether (to the repo) with a real folder, then write the blueprints in it"
    exit 0
  fi
  rm "$AETHER_FOLDER"
  mkdir -p "$AETHER_FOLDER"
  echo "aether: ~/.config/aether linked the repo's folder; it's a real folder now"
}

# Returns 1 with an error when writing blueprints would follow a link, replace
# a file, or put this machine's paths in the repo.
check_blueprints_folder() {
  if [[ -L $BLUEPRINTS_FOLDER || (-e $BLUEPRINTS_FOLDER && ! -d $BLUEPRINTS_FOLDER) ]]; then
    echo "aether: ~/.config/aether/blueprints is a link or a file, not a folder; left it alone" >&2
    return 1
  fi
  if [[ $(print_physical_folder "$AETHER_FOLDER")/ == "$(print_physical_folder "$DOTFILES_REPO")"/* ]]; then
    echo "aether: ~/.config/aether is inside the repo; the copies would end up in git" >&2
    return 1
  fi
}

# Copies the blueprints Aether saved that the repo doesn't have into the repo.
copy_new_blueprints_to_repo() {
  local machine_file blueprint_name
  for machine_file in "$BLUEPRINTS_FOLDER"/*.json; do
    blueprint_name="${machine_file##*/}"
    # Not a file: there were no blueprints, and this is the pattern itself.
    if [[ ! -f $machine_file || -e $REPO_AETHER_FOLDER/blueprints/$blueprint_name ]]; then
      continue
    fi
    if [[ $dry_run == true ]]; then
      echo "dry run, would copy ~/.config/aether/blueprints/$blueprint_name into the repo"
      continue
    fi
    mkdir -p "$REPO_AETHER_FOLDER/blueprints"
    print_with_portable_paths "$machine_file" >"$REPO_AETHER_FOLDER/blueprints/$blueprint_name"
    echo "aether: copied $blueprint_name into the repo (new; commit it)"
  done
}

# Writes the repo's blueprints into ~/.config/aether/blueprints, except the
# ones that are already the same there.
write_blueprints() {
  local repo_file machine_file written_count=0
  for repo_file in "$REPO_AETHER_FOLDER"/blueprints/*.json; do
    if [[ ! -f $repo_file ]]; then
      continue
    fi
    machine_file="$BLUEPRINTS_FOLDER/${repo_file##*/}"
    if [[ -f $machine_file ]] && print_with_machine_paths "$repo_file" | cmp -s - "$machine_file"; then
      continue
    fi
    if [[ $dry_run == true ]]; then
      echo "dry run, would write ~/.config/aether/blueprints/${repo_file##*/} with this machine's paths"
      continue
    fi
    write_machine_file "$repo_file" "$machine_file"
    written_count=$((written_count + 1))
  done
  if [[ $written_count -gt 0 ]]; then
    echo "aether: wrote $written_count blueprint(s) in ~/.config/aether/blueprints with this machine's paths"
  fi
}

# Copies file $1 (settings.json or favorites.json) to the side that didn't
# change. Both sides change: Aether saves these, and git pull brings the
# repo's. When both did, Aether's goes into the repo, and git still has the
# repo's: commit the new one, or check out the old one and run this again.
sync_settings_file() {
  local file_name="$1" copy_to="" reason=""
  local repo_file="$REPO_AETHER_FOLDER/$file_name"
  local machine_file="$AETHER_FOLDER/$file_name"
  local last_synced_file="$LAST_SYNCED_FOLDER/$file_name"

  # Decide which way to copy. Both the same: copy_to stays empty.
  if [[ ! -f $repo_file && ! -f $machine_file ]]; then
    return 0
  elif [[ ! -f $machine_file ]]; then
    copy_to=machine
  elif [[ ! -f $repo_file ]]; then
    copy_to=repo reason="new"
  elif ! print_with_machine_paths "$repo_file" | cmp -s - "$machine_file"; then
    if [[ -f $last_synced_file ]] && cmp -s "$machine_file" "$last_synced_file"; then
      copy_to=machine # only the repo's changed
    elif [[ -f $last_synced_file ]] && print_with_machine_paths "$repo_file" | cmp -s - "$last_synced_file"; then
      copy_to=repo reason="changed in Aether"
    else
      copy_to=repo reason="changed in Aether and in the repo; git diff shows both"
    fi
  fi

  if [[ $dry_run == true ]]; then
    case "$copy_to" in
      machine) echo "dry run, would write ~/.config/aether/$file_name with this machine's paths" ;;
      repo) echo "dry run, would copy ~/.config/aether/$file_name into the repo ($reason)" ;;
    esac
    return 0
  fi

  case "$copy_to" in
    machine)
      write_machine_file "$repo_file" "$machine_file"
      echo "aether: wrote ~/.config/aether/$file_name with this machine's paths"
      ;;
    repo)
      print_with_portable_paths "$machine_file" >"$repo_file"
      echo "aether: copied $file_name into the repo ($reason; commit it)"
      ;;
  esac
  # Remember this version for the next run, also when nothing was copied.
  mkdir -p "$LAST_SYNCED_FOLDER"
  cp "$machine_file" "$last_synced_file"
}

# Aether themes Omarchy, which is Linux only.
case "${DOTYARD_PLATFORM:-}" in
  mac | windows) exit 0 ;;
esac

if ! command -v aether >/dev/null 2>&1 && [[ ! -x $AETHER_BINARY ]]; then
  install_aether
elif [[ ${DOTYARD_COMMAND:-} == update && ${DOTYARD_PLATFORM:-} != arch ]]; then
  update_aether # pacman updates Arch's
fi

# No Aether files in the dotfiles repo: nothing to keep the same.
if [[ -z $DOTFILES_REPO || ! -d $REPO_AETHER_FOLDER ]]; then
  exit 0
fi
replace_folder_link
check_blueprints_folder
copy_new_blueprints_to_repo
write_blueprints
sync_settings_file settings.json
sync_settings_file favorites.json
