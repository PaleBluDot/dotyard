#!/usr/bin/env bats
#
# dotyard archive puts away a tool: its links go, and its config moves from
# config/ to archive/ in the dotfiles repo. Nothing is ever lost or replaced.

load ../fake-machine

setup() {
  create_fake_machine
}

@test "archive removes the links and moves the config" {
  dotyard link git fd
  local ignore_text head_before
  ignore_text="$(cat "$DOTFILES_REPO/config/fd/ignore")"
  head_before="$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$DOTFILES_REPO/config/fd"
  assert_file_text "$DOTFILES_REPO/archive/fd/ignore" "$ignore_text"
  assert_same_text "git" "$(tools_in_config tools)"
  # The package stays, and nothing is committed.
  assert_contains "$(ls "$FAKE_MACHINE/installed-programs")" "fdfind"
  assert_same_text "$head_before" "$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  assert_contains "$output" "mv $DOTFILES_REPO/archive/fd $DOTFILES_REPO/config/fd"
}

@test "archive puts a backup back" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  run --separate-stderr dotyard archive --force git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
}

@test "an archived tool isn't a tool, until it is moved back" {
  dotyard link fd
  dotyard archive --force fd
  assert_same_text "git
starship" "$(dotyard list tools)"
  run --separate-stderr dotyard link fd
  assert_exit_code 2
  assert_contains "$stderr" "unknown tool: fd"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "already archived"

  mv "$DOTFILES_REPO/archive/fd" "$DOTFILES_REPO/config/fd"
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "archive never replaces something in the archive, also with --force" {
  dotyard link git fd
  mkdir -p "$DOTFILES_REPO/archive/fd"
  echo "older" >"$DOTFILES_REPO/archive/fd/ignore"
  local files_before
  files_before="$(describe_home_and_repo)"
  # git could be archived, but nothing starts when one of the tools can't.
  run --separate-stderr dotyard archive --force git fd
  assert_exit_code 1
  assert_contains "$stderr" "archive/fd already exists"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "archive asks first" {
  skip_without_terminal_support
  dotyard link fd
  run dotyard_with_answer n archive fd
  assert_exit_code 1
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_repo_unchanged
  run dotyard_with_answer y archive fd
  assert_exit_code 0
  assert_nothing_at "$DOTFILES_REPO/config/fd"
}

@test "archive keeps a required tool without --force" {
  dotyard link --required fd
  run --separate-stderr dotyard archive fd
  assert_exit_code 1
  assert_contains "$stderr" "required"
  assert_repo_unchanged
}
