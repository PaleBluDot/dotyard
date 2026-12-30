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

@test "help starts with dotyard's own version, not the dotfiles repo's" {
  start_with_installed_release 1.0.0
  run --separate-stderr dotyard help
  assert_exit_code 0
  assert_same_text "dotyard 1.0.0" "${lines[0]}"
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
