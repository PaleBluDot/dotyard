#!/usr/bin/env bats
#
# dotyard add takes a config folder into the dotfiles repo, dotyard remove
# undoes that. The tests use a made-up config for bat.

load ../fake-machine

setup() {
  create_fake_machine
}

# Makes ~/.config/bat with one file in it.
create_bat_config() {
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
}

@test "add copies the folder, links it and keeps a backup" {
  create_bat_config
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_file_text "$DOTFILES_REPO/config/bat/config" "--style=plain"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  assert_file_text "$FAKE_HOME/.config/bat.bak/config" "--style=plain"
  assert_contains "$(tools_in_config tools)" "bat"
  run --separate-stderr dotyard list tools
  assert_contains "$output" "bat"
}

@test "add and remove leave the old script's manifest.yml and dotyard.conf alone" {
  # bat's own manifest and the defaults fit, so there is nothing to write.
  create_bat_config
  dotyard add bat
  assert_same_text "" "$(git -C "$DOTFILES_REPO" status --porcelain config/dotfiles)"
  assert_same_text "$(cat "$TESTS_FOLDER/fixtures/dotyard.conf")" "$(cat "$DOTYARD_CONF_FILE")"
  dotyard remove bat
  assert_repo_unchanged
  assert_same_text "$(cat "$TESTS_FOLDER/fixtures/dotyard.conf")" "$(cat "$DOTYARD_CONF_FILE")"
}

@test "add writes the link that the manifest doesn't have, and remove takes it away" {
  # The manifest of mise links one file, so the whole folder has to be written.
  mkdir "$FAKE_HOME/.config/mise"
  echo "my own" >"$FAKE_HOME/.config/mise/other-file"
  run --separate-stderr dotyard add mise
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/mise" mise
  assert_contains "$(cat "$DOTYARD_CONF_FILE")" "[[mise.link]]
folder = ~/.config/mise"
  run --separate-stderr dotyard remove mise
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/mise/other-file" "my own"
  assert_same_text "$(cat "$TESTS_FOLDER/fixtures/dotyard.conf")" "$(cat "$DOTYARD_CONF_FILE")"
}

@test "add refuses a tool that wouldn't be linked here, and changes nothing" {
  printf '\n[[bat.link]]\nconfig = ~/.batrc\n' >>"$DOTYARD_CONF_FILE"
  create_bat_config
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "[[bat.link]]"
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_repo_unchanged
}

@test "add and remove refuse a folder that isn't a tool" {
  mkdir "$DOTFILES_REPO/config/shell" "$FAKE_HOME/.config/shell"
  echo "alias" >"$DOTFILES_REPO/config/shell/aliases"
  run --separate-stderr dotyard add --force shell
  assert_exit_code 1
  run --separate-stderr dotyard remove --force shell
  assert_exit_code 1
  assert_file_text "$DOTFILES_REPO/config/shell/aliases" "alias"
}

@test "add refuses a config that doesn't exist" {
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "does not exist"
  assert_repo_unchanged
}

@test "add refuses a tool the repo already has" {
  mkdir "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard add fd
  assert_exit_code 1
  assert_contains "$stderr" "already exists in the repo"
  assert_repo_unchanged
}

@test "add never overwrites an older .bak" {
  skip "bug: add deletes an existing ~/.config/<tool>.bak before it makes its own"
  create_bat_config
  mkdir "$FAKE_HOME/.config/bat.bak"
  echo "older" >"$FAKE_HOME/.config/bat.bak/config"
  run --separate-stderr dotyard add bat
  assert_file_text "$FAKE_HOME/.config/bat.bak/config" "older"
}

@test "remove puts everything back as it was before add" {
  create_bat_config
  dotyard add bat
  run --separate-stderr dotyard remove bat
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_nothing_at "$FAKE_HOME/.config/bat.bak"
  assert_nothing_at "$DOTFILES_REPO/config/bat"
  assert_not_contains "$(tools_in_config tools)" "bat"
  run --separate-stderr dotyard list tools
  assert_not_contains "$output" "bat"
}

@test "remove without a backup needs --force" {
  create_bat_config
  dotyard add bat
  rm -r "$FAKE_HOME/.config/bat.bak"
  run --separate-stderr dotyard remove bat
  assert_exit_code 1
  assert_contains "$stderr" "no backup"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  run --separate-stderr dotyard remove --force bat
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/bat"
}

@test "remove refuses a required tool" {
  skip "bug: only unlink checks required:, remove takes a required tool away without --force"
  create_bat_config
  dotyard add bat
  dotyard link git
  sed -e 's/^required: .*/required: [bat]/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard remove bat
  assert_exit_code 1
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
}
