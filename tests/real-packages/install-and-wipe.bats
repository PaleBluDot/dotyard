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

# Undoes the changes in manifest.yml. add puts the tools in alphabetical order,
# and remove leaves them that way. A later test wants an unchanged repo.
put_manifest_back() {
  git -C "$DOTFILES_REPO" checkout --quiet config/dotfiles/manifest.yml
  assert_repo_unchanged
}

# Checks whether fd is installed. Debian calls the command fdfind.
is_fd_installed() {
  hash -r
  command -v fd >/dev/null || command -v fdfind >/dev/null
}

@test "doctor on a new machine installs yq" {
  # Without the test's own yq, so dotyard has to get one.
  FAKE_PATH="${FAKE_PATH/"$TEST_TOOLS/yq:"/}"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "all checks passed"
  assert_contains "$output" "mikefarah"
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
  # The package manager's own words are on no line of the manifest.
  assert_exit_code 0
  assert_same_text "null" "$("$TEST_TOOLS/yq/yq" eval '.tools."no-such-tool".package' \
    "$DOTFILES_REPO/config/dotfiles/manifest.yml")"
  dotyard remove no-such-tool
  assert_nothing_at "$DOTFILES_REPO/config/no-such-tool"
  put_manifest_back
}

@test "add finds the package a command came from" {
  mkdir "$FAKE_HOME/.config/bash"
  run --separate-stderr dotyard add bash
  assert_exit_code 0
  assert_same_text "bash" "$("$TEST_TOOLS/yq/yq" eval '.tools.bash.package.*' \
    "$DOTFILES_REPO/config/dotfiles/manifest.yml")"
  dotyard remove bash
  put_manifest_back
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

@test "a package removed without dotyard comes off dotyard.conf" {
  remove_fd_without_dotyard
  run --separate-stderr dotyard doctor git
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
