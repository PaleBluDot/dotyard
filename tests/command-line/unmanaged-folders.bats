#!/usr/bin/env bats
#
# dotyard status ends with the folders in ~/.config that dotyard doesn't manage.

load ../fake-machine

setup() {
  create_fake_machine
}

# Makes a folder in ~/.config with a config file in it.
# Argument 1: the name of the folder.
create_config_folder() {
  mkdir "$FAKE_HOME/.config/$1"
  echo "setting" >"$FAKE_HOME/.config/$1/config"
}

@test "status names the folders that dotyard add can take" {
  dotyard link git fd
  create_config_folder bat
  # Only caches, and an empty folder: nothing to add.
  mkdir -p "$FAKE_HOME/.config/some-app/GPUCache" "$FAKE_HOME/.config/empty-app"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard status
  assert_exit_code 0
  # fd is a link into the repo, git is a folder with a link in it, and dotyard
  # has its own folder.
  assert_contains "$output" "doesn't manage: 1
  bat
  dotyard add <name>"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "status shows ten names, and all of them with --verbose" {
  local number
  for number in 01 02 03 04 05 06 07 08 09 10 11; do
    create_config_folder "app-$number"
  done
  run --separate-stderr dotyard status
  assert_contains "$output" "doesn't manage: 11"
  assert_contains "$output" "app-10, ..."
  assert_not_contains "$output" "app-11"
  run --separate-stderr dotyard status --verbose
  assert_contains "$output" "app-10, app-11"
}

@test "status leaves out backups and archived tools" {
  create_config_folder bat
  create_config_folder bat.bak
  create_config_folder foot
  mkdir -p "$DOTFILES_REPO/archive/foot"
  run --separate-stderr dotyard status
  assert_contains "$output" "doesn't manage: 1
  bat
"
}

@test "status says nothing when there are no such folders" {
  run --separate-stderr dotyard status
  assert_exit_code 0
  assert_not_contains "$output" "doesn't manage"
}
