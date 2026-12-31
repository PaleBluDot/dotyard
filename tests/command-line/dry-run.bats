#!/usr/bin/env bats
#
# --dry-run changes nothing and never calls sudo, for every command that has it.

load ../fake-machine

setup() {
  create_fake_machine
}

# Runs a command with --dry-run and compares everything before and after.
# sudo refuses, and is in the command log when dotyard called it anyway.
# Arguments: the command and its arguments.
assert_dry_run_changes_nothing() {
  local files_before
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  : >"$COMMAND_LOG"
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard "$@" --dry-run
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo"
}

@test "link on a new machine" {
  assert_dry_run_changes_nothing link git starship fd
  assert_exit_code 0
  assert_contains "$output" "dry run"
}

@test "link --required" {
  assert_dry_run_changes_nothing link --required git
  assert_exit_code 0
}

@test "link with files, folders and links in the way" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  mkdir "$FAKE_HOME/.config/fd"
  ln -s /somewhere/else "$FAKE_HOME/.config/starship.toml"
  assert_dry_run_changes_nothing link git starship fd
  assert_dry_run_changes_nothing link git starship fd --force
}

@test "unlink, with a backup to put back" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  mkdir "$FAKE_HOME/.config/git"
  mv "$FAKE_HOME/.gitconfig" "$FAKE_HOME/.gitconfig.bak"
  dotyard link git fd
  assert_dry_run_changes_nothing unlink git fd
  assert_exit_code 0
}

@test "add" {
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
  assert_dry_run_changes_nothing add bat
  assert_exit_code 0
}

@test "remove" {
  mkdir "$FAKE_HOME/.config/bat"
  dotyard add bat
  assert_dry_run_changes_nothing remove bat
  assert_exit_code 0
}

@test "archive" {
  dotyard link git fd
  assert_dry_run_changes_nothing archive git fd
  assert_exit_code 0
  assert_contains "$output" "dry run"
}

@test "wipe" {
  dotyard link git fd
  assert_dry_run_changes_nothing wipe
  assert_exit_code 0
  assert_contains "$output" "nothing changed"
}

@test "doctor" {
  assert_dry_run_changes_nothing doctor
}

@test "doctor fix" {
  assert_dry_run_changes_nothing doctor fix
  # The problems are still there.
  assert_exit_code 1
  assert_contains "$output" "make the dotyard command"
}
