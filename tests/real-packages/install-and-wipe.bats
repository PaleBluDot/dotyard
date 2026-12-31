#!/usr/bin/env bats
#
# One machine from new to wiped, with the distro's real package manager and
# real sudo. The tests are the steps of one story: they share a home and run
# in order, so when one fails the later ones usually fail too.
#
# These really install and remove packages. They only run in a container that
# is thrown away afterwards, never directly on a CI machine.

load ../fake-machine

setup_file() {
  if [[ ! -f /etc/dotyard-test-container ]]; then
    echo "These tests install real packages. Run them with: tests/run" >&2
    return 1
  fi
}

# Runs before every test. The machine is made before the first one only.
setup() {
  # All tests of this file share this folder. bats removes it at the end.
  BATS_TEST_TMPDIR="$BATS_FILE_TMPDIR"
  if [[ $BATS_TEST_NUMBER -eq 1 ]]; then
    create_fake_machine
    # Take the pretend commands away again: this file needs the real ones.
    rm "$FAKE_MACHINE"/commands/*
  fi
  set_fake_machine_paths
}

# Removes the fd package the way a user would, without dotyard.
remove_fd_without_dotyard() {
  if command -v apt >/dev/null; then
    sudo apt remove -y fd-find
  elif command -v dnf >/dev/null; then
    sudo dnf remove -y fd-find
  else
    sudo pacman -R --noconfirm fd
  fi
}

# Runs once, after the last test. The files after this one run in the same container, and
# they expect that fd isn't installed.
teardown_file() {
  if is_fd_installed; then
    remove_fd_without_dotyard
  fi
}

# Checks whether fd is installed. Debian calls the command fdfind.
is_fd_installed() {
  hash -r
  command -v fd >/dev/null || command -v fdfind >/dev/null
}

@test "doctor fix on a new machine makes the dotyard command" {
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  assert_contains "$output" "no problems left"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "all checks passed"
}

@test "link installs a missing package and links its config" {
  run is_fd_installed
  assert_exit_code 1
  run --separate-stderr dotyard link --required git
  assert_exit_code 0
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  is_fd_installed
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "add saves no package for a tool that isn't installed" {
  mkdir "$FAKE_HOME/.config/no-such-tool"
  run --separate-stderr dotyard add no-such-tool
  # Not the package manager's own words, but a - for: nothing to install.
  assert_exit_code 0
  assert_contains "$(grep -A 1 -F '[[no-such-tool.package]]' "$DOTYARD_CONFIG_FILE")" " = -"
  dotyard remove no-such-tool
  assert_nothing_at "$DOTFILES_REPO/config/no-such-tool"
  # remove leaves the package section. Delete it, for the tests after this one.
  sed -e '/^\[\[no-such-tool.package\]\]/,/ = -$/d' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  assert_repo_unchanged
}

@test "add finds the package a command came from" {
  mkdir "$FAKE_HOME/.config/bash"
  run --separate-stderr dotyard add bash
  assert_exit_code 0
  assert_contains "$output$stderr" ": bash ("
  # The default package has the tool's name, so there is nothing to save.
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bash.package]]"
  dotyard remove bash
  assert_repo_unchanged
}

@test "status shows the tool as installed and linked" {
  run --separate-stderr dotyard status fd
  assert_exit_code 0
  assert_contains "$output" "tools (dotyard.conf)"
  assert_contains "$output" "version:"
  assert_not_contains "$output" "problem:"
  assert_not_contains "$output" "installed:  no"
}

@test "a second link changes nothing" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "doctor fix installs a package that is missing" {
  dotyard unlink fd
  run is_fd_installed
  assert_exit_code 1
  # The user puts it back by hand.
  sed 's/^\[\[tools\]\]$/&\
fd/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  is_fd_installed
}

@test "doctor fix leaves a package that was removed without dotyard" {
  remove_fd_without_dotyard
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" "to install it again: dotyard link fd, to stop using it: dotyard unlink fd"
  run is_fd_installed
  assert_exit_code 1
}

@test "a package removed without dotyard comes off dotyard.conf" {
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "took off (not installed any more): fd"
  assert_same_text "" "$(tools_in_config tools)"
  assert_same_text "git" "$(tools_in_config required)"
}

@test "unlink removes the package and puts the backup back" {
  # The link of the removed package is still there. Make this a fresh start,
  # with a file of the user's own that link has to keep.
  rm "$FAKE_HOME/.config/fd"
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link fd
  is_fd_installed
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  run is_fd_installed
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
}

@test "wipe removes what dotyard set up and keeps the required package" {
  rm -r "$FAKE_HOME/.config/fd"
  dotyard link fd
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 0
  run is_fd_installed
  assert_exit_code 1
  command -v git
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_repo_unchanged
}

@test "link after a wipe sets up the same tools again" {
  run --separate-stderr dotyard link
  assert_exit_code 0
  is_fd_installed
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}
