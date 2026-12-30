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
# dry-run: yes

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
# Holds settings.json and favorites.json as they were when both sides were last
# the same, to tell which side changed since.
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
  if [[ $dry_run == true ]]; then
    echo "dry run, would install the libraries Aether needs: $(print_missing_libraries)"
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
  else
    echo "aether: installed the libraries it needs (GTK 4 and WebKitGTK 6.0)"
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
# ones that are already the same there. A different one with the same name is
# kept as <name>.bak first. When that backup can't be made because there is
# one already, the blueprint is left as it is.
write_blueprints() {
  local repo_file machine_file blueprint_name written_count=0
  for repo_file in "$REPO_AETHER_FOLDER"/blueprints/*.json; do
    if [[ ! -f $repo_file ]]; then
      continue
    fi
    blueprint_name="${repo_file##*/}"
    machine_file="$BLUEPRINTS_FOLDER/$blueprint_name"
    if [[ -f $machine_file ]]; then
      if print_with_machine_paths "$repo_file" | cmp -s - "$machine_file"; then
        continue
      fi
      if ! back_up_machine_file "blueprints/$blueprint_name"; then
        continue
      fi
    fi
    if [[ $dry_run == true ]]; then
      echo "dry run, would write ~/.config/aether/blueprints/$blueprint_name with this machine's paths"
      continue
    fi
    write_machine_file "$repo_file" "$machine_file"
    written_count=$((written_count + 1))
  done
  if [[ $written_count -gt 0 ]]; then
    echo "aether: wrote $written_count blueprint(s) in ~/.config/aether/blueprints with this machine's paths"
  fi
}

# Remembers this machine's file $1 as it is now, for the next run to compare
# with. A dry run remembers nothing.
remember_synced_file() {
  local file_name="$1"
  if [[ $dry_run == true ]]; then
    return 0
  fi
  mkdir -p "$LAST_SYNCED_FOLDER"
  cp "$AETHER_FOLDER/$file_name" "$LAST_SYNCED_FOLDER/$file_name"
}

# Writes the repo's file $1 into ~/.config/aether and remembers it.
copy_settings_to_machine() {
  local file_name="$1"
  if [[ $dry_run == true ]]; then
    echo "dry run, would write ~/.config/aether/$file_name with this machine's paths"
    return 0
  fi
  write_machine_file "$REPO_AETHER_FOLDER/$file_name" "$AETHER_FOLDER/$file_name"
  echo "aether: wrote ~/.config/aether/$file_name with this machine's paths"
  remember_synced_file "$file_name"
}

# Writes this machine's file $1 into the repo and remembers it. Only for a
# file the repo doesn't have, or hasn't changed since the last sync.
# Argument 2: why, for the message.
copy_settings_to_repo() {
  local file_name="$1" reason="$2"
  if [[ $dry_run == true ]]; then
    echo "dry run, would copy ~/.config/aether/$file_name into the repo ($reason)"
    return 0
  fi
  print_with_portable_paths "$AETHER_FOLDER/$file_name" >"$REPO_AETHER_FOLDER/$file_name"
  echo "aether: copied $file_name into the repo ($reason; commit it)"
  remember_synced_file "$file_name"
}

# Copies this machine's file $1 to <name>.bak next to it. The name is a path in
# ~/.config/aether, such as settings.json or blueprints/<name>.json. Returns 1
# with a "next:" line when there is a backup already: that one is never
# replaced. Ends the hook with exit code 1 when the copy fails.
back_up_machine_file() {
  local file_name="$1"
  local machine_file="$AETHER_FOLDER/$file_name"
  if [[ -e $machine_file.bak || -L $machine_file.bak ]]; then
    echo "next: ~/.config/aether/$file_name differs from the repo's, and $file_name.bak is in the way of a backup; move $file_name.bak away, then run: dotyard link aether"
    return 1
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would copy ~/.config/aether/$file_name to $file_name.bak"
    return 0
  fi
  # "set -e" does nothing in a function called from an "if", so a failed copy
  # has to stop the hook here, before the file is overwritten.
  cp "$machine_file" "$machine_file.bak" || exit 1
  echo "aether: kept this machine's $file_name as ~/.config/aether/$file_name.bak"
}

# True (exit 0) when the repo's file $1 is still what it was at the last sync.
# The remembered file has this machine's paths, so one of the two has to be
# rewritten first. Both ways are tried: a path in ~/.config/omarchy, or a full
# path in the repo's file, comes out the same in only one of them.
repo_file_is_unchanged() {
  local repo_file="$REPO_AETHER_FOLDER/$1" last_synced_file="$LAST_SYNCED_FOLDER/$1"
  print_with_machine_paths "$repo_file" | cmp -s - "$last_synced_file" ||
    print_with_portable_paths "$last_synced_file" | cmp -s - "$repo_file"
}

# Makes file $1 (settings.json or favorites.json) the same on both sides.
# Either side can change: Aether saves these files, and git pull brings the
# repo's. The side that changed since the last sync goes over the other one.
# When both did, nothing is copied and a "next:" line leaves the choice to you.
sync_settings_file() {
  local file_name="$1"
  local repo_file="$REPO_AETHER_FOLDER/$file_name"
  local machine_file="$AETHER_FOLDER/$file_name"
  local last_synced_file="$LAST_SYNCED_FOLDER/$file_name"

  if [[ ! -f $repo_file && ! -f $machine_file ]]; then
    return 0
  elif [[ ! -f $machine_file ]]; then
    copy_settings_to_machine "$file_name"
  elif [[ ! -f $repo_file ]]; then
    copy_settings_to_repo "$file_name" "new"
  elif print_with_machine_paths "$repo_file" | cmp -s - "$machine_file"; then
    remember_synced_file "$file_name"
  elif [[ ! -f $last_synced_file ]]; then
    # Never synced here, so nothing says which one is newer. The repo's wins,
    # and this machine's is kept as a backup.
    if back_up_machine_file "$file_name"; then
      copy_settings_to_machine "$file_name"
    fi
  elif cmp -s "$machine_file" "$last_synced_file"; then
    copy_settings_to_machine "$file_name"
  elif repo_file_is_unchanged "$file_name"; then
    copy_settings_to_repo "$file_name" "changed in Aether"
  else
    echo "next: $file_name changed both in Aether and in the repo, so neither was touched; move away the one you don't want (~/.config/aether/$file_name or config/aether/$file_name in the repo), then run: dotyard link aether"
  fi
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
# Checked on every run, not only after an install: an earlier run may have
# stopped halfway, and a newer release can need other libraries.
if [[ -x $AETHER_BINARY ]]; then
  install_missing_libraries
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
