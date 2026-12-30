#!/usr/bin/env bats
#
# dotyard updates itself, and shows its own version. A pretend curl serves the
# releases, so nothing is downloaded.

load ../fake-machine
load ../fake-release

setup() {
  create_fake_machine
  set_install_paths
  publish_release 1.0.0
  publish_release 1.2.0
}

# Puts dotyard where a package has it, inside the fake machine, and lets the
# function dotyard run that one from now on.
# Argument 1: the folder with bin/ and share/. Default: usr, as for a deb, rpm or
# Arch package.
start_with_installed_package() {
  local package_folder="$FAKE_MACHINE/${1:-usr}"
  create_release_folder 1.0.0 "$package_folder/share/dotyard"
  mkdir -p "$package_folder/bin"
  mv "$package_folder/share/dotyard/dotyard" "$package_folder/bin/dotyard"
  DOTYARD_PROGRAM="$package_folder/bin/dotyard"
}

# Makes a clone of dotyard's repo with a release tag, and lets the function
# dotyard run that one from now on.
start_with_clone() {
  local clone_folder="$FAKE_MACHINE/clone"
  mkdir "$clone_folder"
  cp -R "$PROJECT_FOLDER/dotyard" "$PROJECT_FOLDER/src" "$clone_folder/"
  git init --quiet --template= "$clone_folder"
  git -C "$clone_folder" add .
  commit_in_repo "$clone_folder" "feat: pretend dotyard"
  DOTYARD_PROGRAM="$clone_folder/dotyard"
}

# Gives the dotfiles repo an origin, which dotyard update needs.
create_dotfiles_origin() {
  git clone --quiet --bare "$DOTFILES_REPO" "$FAKE_MACHINE/dotfiles-origin"
  git -C "$DOTFILES_REPO" remote add origin "$FAKE_MACHINE/dotfiles-origin"
  git -C "$DOTFILES_REPO" fetch --quiet origin
  git -C "$DOTFILES_REPO" branch --quiet --set-upstream-to \
    "origin/$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
}

# Waits for the check that dotyard update leaves running in the background.
wait_for_version_check() {
  local seconds
  for seconds in 1 2 3 4 5 6 7 8 9 10; do
    if [[ -f $FAKE_HOME/.local/state/dotyard/version-check-answer ]]; then
      return 0
    fi
    sleep 1
  done
  fail_test "no answer from the version check after $seconds seconds"
}

# ─── The version ────────────────────────────────────────────────────────

@test "--version shows the version of a release" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard --version
  assert_exit_code 0
  assert_same_text "dotyard 1.0.0" "$output"
}

@test "info shows dotyard's own version and how it was installed" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "version:         1.0.0"
  assert_contains "$output" "installed as:    release"
}

@test "--version in a clone shows what git describes" {
  start_with_clone
  assert_same_text "dotyard 0.0.0-dev" "$(dotyard --version)"
  git -C "$FAKE_MACHINE/clone" tag v3.2.1
  assert_same_text "dotyard 3.2.1" "$(dotyard --version)"
}

# ─── self-update ────────────────────────────────────────────────────────

@test "self-update installs the latest release" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard self-update
  assert_exit_code 0
  assert_contains "$output" "1.0.0 → 1.2.0"
  assert_installed_version 1.2.0
}

@test "self-update does nothing when this is the latest release" {
  start_with_installed_release 1.2.0
  run --separate-stderr dotyard self-update
  assert_exit_code 0
  assert_contains "$output" "is the latest version"
  assert_not_contains "$(cat "$COMMAND_LOG")" "/download/"
}

@test "self-update --check only reports" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard self-update --check
  assert_exit_code 0
  assert_contains "$output" "dotyard 1.2.0 is out (this is 1.0.0)"
  assert_contains "$output" "dotyard self-update"
  assert_installed_version 1.0.0
}

@test "self-update --version installs that version, also an older one" {
  start_with_installed_release 1.2.0
  run --separate-stderr dotyard self-update --version 1.0.0
  assert_exit_code 0
  assert_installed_version 1.0.0
}

@test "self-update refuses a version that doesn't exist or isn't one" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard self-update --version 9.9.9
  assert_exit_code 1
  assert_contains "$stderr" "404"
  run --separate-stderr dotyard self-update --version newest
  assert_exit_code 2
  run --separate-stderr dotyard self-update --version
  assert_exit_code 2
  assert_installed_version 1.0.0
}

@test "self-update --dry-run changes nothing" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard self-update --dry-run
  assert_exit_code 0
  assert_contains "$output" "would replace dotyard 1.0.0 with 1.2.0"
  assert_installed_version 1.0.0
}

@test "self-update keeps the old version when the checksum is wrong" {
  start_with_installed_release 1.0.0
  echo "something else" >>"$FAKE_MACHINE/releases/v1.2.0/dotyard.tar.gz"
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "wrong SHA-256"
  assert_installed_version 1.0.0
}

@test "self-update keeps the old version when the download stops halfway" {
  start_with_installed_release 1.0.0
  touch "$FAKE_MACHINE/download-stops-halfway"
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "failed"
  assert_installed_version 1.0.0
}

# ─── The user's own files in the install folder ─────────────────────────

@test "self-update keeps a release with a changed file" {
  start_with_installed_release 1.0.0
  echo "# my change" >>"$INSTALL_FOLDER/manifests/bash.conf"
  run --separate-stderr dotyard self-update
  assert_exit_code 0
  assert_contains "$stderr" "kept the old dotyard in $INSTALL_FOLDER.old"
  assert_installed_version 1.2.0 dotyard.old
  assert_contains "$(cat "$INSTALL_FOLDER.old/manifests/bash.conf")" "# my change"
}

@test "self-update never overwrites a folder that it kept earlier" {
  start_with_installed_release 1.0.0
  echo "first" >"$INSTALL_FOLDER/notes"
  dotyard self-update
  echo "second" >"$INSTALL_FOLDER/notes"
  dotyard self-update --version 1.0.0
  assert_installed_version 1.0.0 dotyard.old dotyard.old-2
  assert_file_text "$INSTALL_FOLDER.old/notes" "first"
  assert_file_text "$INSTALL_FOLDER.old-2/notes" "second"
}

@test "self-update keeps a release without a list of its files" {
  start_with_installed_release 1.0.0
  rm "$INSTALL_FOLDER/installed-files.sha256"
  run --separate-stderr dotyard self-update
  assert_exit_code 0
  assert_contains "$stderr" "no list of its installed files"
  assert_installed_version 1.2.0 dotyard.old
}

# ─── Stopped halfway, or two at once ────────────────────────────────────

@test "self-update cleans up when it is stopped during the download" {
  start_with_installed_release 1.0.0
  # A tar that stops the dotyard that runs it.
  printf '#!/bin/sh\nkill -s TERM "$PPID"\n' >"$FAKE_MACHINE/commands/tar"
  chmod 755 "$FAKE_MACHINE/commands/tar"
  run --separate-stderr dotyard self-update
  if [[ $status -eq 0 ]]; then
    fail_test "expected self-update to stop"
  fi
  assert_installed_version 1.0.0
}

@test "self-update finishes when it is stopped between the two moves" {
  start_with_installed_release 1.0.0
  # shellcheck disable=SC2016  # the pretend mv fills in PPID
  run_between_the_moves 'kill -s INT "$PPID"; kill -s TERM "$PPID"; kill -s HUP "$PPID"'
  run --separate-stderr dotyard self-update
  assert_exit_code 0
  assert_installed_version 1.2.0
}

@test "the next install puts the old version back after a kill between the two moves" {
  start_with_installed_release 1.0.0
  # shellcheck disable=SC2016  # the pretend mv fills in PPID
  run_between_the_moves 'kill -s KILL "$PPID"'
  run --separate-stderr dotyard self-update
  assert_nothing_at "$INSTALL_FOLDER"
  rm "$FAKE_MACHINE/commands/mv"

  # There is no installed dotyard now, so this is the installer.
  DOTYARD_PROGRAM="$FAKE_MACHINE/unpacked/dotyard-1.2.0/dotyard"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "the old dotyard is back"
  assert_contains "$stderr" "rm -rf \"$INSTALL_FOLDER.download\""
  assert_installed_version 1.0.0 dotyard.download

  # What the message says to do works.
  rm -rf "$INSTALL_FOLDER.download"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_installed_version 1.2.0
}

@test "self-update stops when another install is running, also in a dry run" {
  start_with_installed_release 1.0.0
  mkdir "$INSTALL_FOLDER.download"
  run --separate-stderr dotyard self-update --dry-run
  assert_exit_code 1
  assert_contains "$stderr" "another install of dotyard is running"
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "another install of dotyard is running"
  assert_installed_version 1.0.0 dotyard.download
}

@test "self-update doesn't touch a folder that appears between the two moves" {
  start_with_installed_release 1.0.0
  run_between_the_moves "mkdir '$INSTALL_FOLDER'; echo 'not mine' >'$INSTALL_FOLDER/notes'"
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "the old dotyard is in $INSTALL_FOLDER.old"
  assert_same_text "notes" "$(ls "$INSTALL_FOLDER")"
  DOTYARD_PROGRAM="$INSTALL_FOLDER.old/dotyard"
  assert_same_text "dotyard 1.0.0" "$(dotyard --version)"
}

# ─── A clone ────────────────────────────────────────────────────────────

@test "self-update in a clone says to use git pull" {
  start_with_clone
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "git -C"
  assert_contains "$stderr" "pull"
}

# ─── Installed from a package ───────────────────────────────────────────

@test "self-update leaves a package alone and names the package manager" {
  start_with_installed_package
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  # brew on macOS isn't in a Cellar folder here, so only Linux has a name.
  assert_contains "$stderr" "package manager"
  if [[ $(uname -s) == Linux ]]; then
    assert_contains "$stderr" "sudo apt install --only-upgrade dotyard"
  fi
  assert_same_text "dotyard 1.0.0" "$(dotyard --version)"
}

@test "self-update names Homebrew, also on Linux" {
  start_with_installed_package Cellar/dotyard/1.0.0
  # Homebrew links the command from its own bin folder.
  ln -s "$DOTYARD_PROGRAM" "$FAKE_MACHINE/installed-programs/dotyard"
  DOTYARD_PROGRAM="$FAKE_MACHINE/installed-programs/dotyard"
  run --separate-stderr dotyard self-update
  assert_exit_code 1
  assert_contains "$stderr" "brew upgrade dotyard"
}

@test "doctor makes no command link for a package" {
  start_with_installed_package Cellar/dotyard/1.0.0
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "from a package"
  assert_nothing_at "$COMMAND_LINK"
}

@test "doctor makes the command link for a release" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_same_text "$INSTALL_FOLDER/dotyard" "$(readlink "$COMMAND_LINK")"
}

# ─── The daily check in dotyard update ──────────────────────────────────

@test "update mentions a newer dotyard once a day" {
  create_dotfiles_origin
  start_with_installed_release 1.0.0
  # The answer can come in time for the first run, or be kept for the second.
  # So count how often it is mentioned in three runs.
  dotyard update >"$FAKE_MACHINE/update-output"
  if ! grep -q "1.2.0 is out" "$FAKE_MACHINE/update-output"; then
    wait_for_version_check
  fi
  dotyard update >>"$FAKE_MACHINE/update-output"
  dotyard update >>"$FAKE_MACHINE/update-output"
  assert_same_text 1 "$(grep -c "dotyard 1.2.0 is out" "$FAKE_MACHINE/update-output")"
  assert_same_text 1 "$(grep -c "releases/latest" "$COMMAND_LOG")"
}

@test "update doesn't wait for a slow GitHub" {
  create_dotfiles_origin
  start_with_installed_release 1.0.0
  touch "$FAKE_MACHINE/github-is-slow"
  local seconds_before=$SECONDS
  run --separate-stderr dotyard update
  assert_exit_code 0
  # The pretend curl takes 20 seconds.
  if [[ $((SECONDS - seconds_before)) -ge 15 ]]; then
    fail_test "update waited for the version check"
  fi
}

@test "update works and stays quiet when the version check fails" {
  create_dotfiles_origin
  start_with_installed_release 1.0.0
  rm -r "$FAKE_MACHINE/releases"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_not_contains "$output$stderr" "release"
  assert_not_contains "$output$stderr" "GitHub"
}

@test "check_for_updates: false turns the daily check off" {
  create_dotfiles_origin
  start_with_installed_release 1.0.0
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf 'settings:\n  check_for_updates: false\nrequired: []\ntools: []\n' >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" "releases/latest"
}
