#!/usr/bin/env bats
#
# Installing with "curl ... | bash": dotyard reaches Bash through a pipe, puts
# its latest release in ~/.local/share/dotyard and links its command. A pretend
# curl and gh serve the releases, so nothing is downloaded.

load ../fake-machine
load ../fake-release

setup() {
  create_fake_machine
  set_install_paths
  if [[ $TESTING_LAUNCHER == true ]]; then
    skip "the launcher needs src/ next to it, so only the built file can be piped"
  fi
  publish_release 1.0.0
}

# Makes what the old installer left: a clone of dotyard's repo in the install
# folder, with the command linked to it.
install_with_old_installer() {
  local origin_folder="$FAKE_MACHINE/dotyard-origin"
  git init --quiet --template= "$origin_folder"
  echo "# pretend dotyard" >"$origin_folder/dotyard"
  git -C "$origin_folder" add .
  commit_in_repo "$origin_folder" "feat: pretend dotyard"
  mkdir -p "$(dirname "$INSTALL_FOLDER")" "$(dirname "$COMMAND_LINK")"
  git clone --quiet "$origin_folder" "$INSTALL_FOLDER"
  ln -s "$INSTALL_FOLDER/dotyard" "$COMMAND_LINK"
}

@test "a piped install puts the latest release in ~/.local and links the command" {
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$output" "dotyard 1.0.0 is installed"
  assert_installed_version 1.0.0
  assert_same_text "$INSTALL_FOLDER/dotyard" "$(readlink "$COMMAND_LINK")"
  # All files that ship with dotyard came along.
  assert_same_text "$(ls "$PROJECT_FOLDER/manifests")" "$(ls "$INSTALL_FOLDER/manifests")"
  assert_same_text "$(ls "$PROJECT_FOLDER/hooks")" "$(ls "$INSTALL_FOLDER/hooks")"
}

@test "a piped install works without git" {
  # A git that always fails, in front of the real one.
  printf '#!/bin/sh\nexit 1\n' >"$FAKE_MACHINE/commands/git"
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_installed_version 1.0.0
}

@test "a second piped install updates the first one" {
  pipe_dotyard_into_bash
  publish_release 1.1.0
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_installed_version 1.1.0
}

@test "a piped install says so when there is no release" {
  rm "$FAKE_MACHINE/releases/latest"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "no release yet"
  assert_nothing_at "$INSTALL_FOLDER"
}

@test "a piped install stops at a wrong checksum" {
  echo "something else" >>"$FAKE_MACHINE/releases/v1.0.0/dotyard.tar.gz"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "wrong SHA-256"
  assert_nothing_at "$INSTALL_FOLDER"
  assert_nothing_at "$COMMAND_LINK"
}

@test "a piped install without access explains the 404" {
  touch "$FAKE_MACHINE/releases-are-private"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "404"
  assert_contains "$stderr" "gh auth login"
  assert_nothing_at "$INSTALL_FOLDER"
}

@test "a piped install explains the 404 when gh isn't logged in" {
  touch "$FAKE_MACHINE/releases-are-private"
  install_fake_gh
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "gh auth login"
  assert_nothing_at "$INSTALL_FOLDER"
}

@test "a piped install uses gh while the repo is private" {
  touch "$FAKE_MACHINE/releases-are-private" "$FAKE_MACHINE/gh-is-logged-in"
  install_fake_gh
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh release download v1.0.0"
  assert_installed_version 1.0.0
}

@test "a piped install moves a clone from the old installer aside" {
  install_with_old_installer
  # Work that git status doesn't show: an ignored file and a commit.
  echo "my-notes" >"$INSTALL_FOLDER/.gitignore"
  git -C "$INSTALL_FOLDER" add .
  commit_in_repo "$INSTALL_FOLDER" "feat: my change"
  echo "my own" >"$INSTALL_FOLDER/my-notes"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$stderr" "kept the old dotyard in $INSTALL_FOLDER.old: it is a git clone"
  assert_installed_version 1.0.0 dotyard.old
  assert_nothing_at "$INSTALL_FOLDER/.git"
  assert_file_text "$INSTALL_FOLDER.old/my-notes" "my own"
  assert_same_text "feat: my change" "$(git -C "$INSTALL_FOLDER.old" log -1 --format=%s)"
}

@test "a second piped install keeps a release with an added file" {
  pipe_dotyard_into_bash
  echo "my own" >"$INSTALL_FOLDER/manifests/my-tool.conf"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$stderr" "kept the old dotyard in $INSTALL_FOLDER.old"
  assert_installed_version 1.0.0 dotyard.old
  assert_file_text "$INSTALL_FOLDER.old/manifests/my-tool.conf" "my own"
}

@test "a piped install leaves a folder that isn't dotyard's alone" {
  mkdir -p "$INSTALL_FOLDER"
  echo "my own" >"$INSTALL_FOLDER/notes"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "isn't a dotyard install"
  assert_file_text "$INSTALL_FOLDER/notes" "my own"
}

@test "a piped install doesn't replace another dotyard, not even with --force" {
  mkdir -p "$(dirname "$COMMAND_LINK")"
  echo "my own" >"$COMMAND_LINK"
  run --separate-stderr pipe_dotyard_into_bash --force
  assert_exit_code 1
  assert_contains "$stderr" "already exists"
  assert_file_text "$COMMAND_LINK" "my own"
  assert_nothing_at "$INSTALL_FOLDER"
}

@test "a piped install only replaces a link to another dotyard with --force" {
  mkdir -p "$(dirname "$COMMAND_LINK")"
  ln -s /somewhere/else/dotyard "$COMMAND_LINK"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_same_text "/somewhere/else/dotyard" "$(readlink "$COMMAND_LINK")"
  run --separate-stderr pipe_dotyard_into_bash --force
  assert_exit_code 0
  assert_same_text "$INSTALL_FOLDER/dotyard" "$(readlink "$COMMAND_LINK")"
}

@test "a piped install with --dry-run installs nothing" {
  run --separate-stderr pipe_dotyard_into_bash --dry-run
  assert_exit_code 0
  assert_contains "$output" "would install dotyard 1.0.0"
  assert_nothing_at "$INSTALL_FOLDER"
  assert_nothing_at "$COMMAND_LINK"
}
