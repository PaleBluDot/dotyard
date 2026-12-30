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

@test "add keeps the comments and the other tools in the manifest" {
  create_bat_config
  dotyard add bat
  local manifest_text
  manifest_text="$(cat "$DOTFILES_REPO/config/dotfiles/manifest.yml")"
  assert_contains "$manifest_text" "# Two single files, one of them inside a folder."
  assert_contains "$manifest_text" "# Not in Fedora's own repos"
  assert_contains "$manifest_text" "debian: fd-find"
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

# Makes ~/.config/bat.bak, a backup from an earlier time.
create_older_bat_backup() {
  mkdir "$FAKE_HOME/.config/bat.bak"
  echo "older" >"$FAKE_HOME/.config/bat.bak/config"
}

@test "add stops at an older .bak and changes nothing" {
  create_bat_config
  create_older_bat_backup
  # The first run writes dotyard.conf. This is about the run after it.
  dotyard link git
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "old backup"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  # A dry run says the same.
  run --separate-stderr dotyard add --dry-run bat
  assert_exit_code 1
  assert_contains "$stderr" "old backup"
}

@test "add --force makes no backup and keeps an older .bak" {
  create_bat_config
  create_older_bat_backup
  run --separate-stderr dotyard add --force bat
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  assert_file_text "$FAKE_HOME/.config/bat.bak/config" "older"
}

# Makes bat look like an installed command.
create_bat_command() {
  printf '#!/bin/sh\necho "bat 1.0"\n' >"$FAKE_MACHINE/installed-programs/bat"
  chmod 755 "$FAKE_MACHINE/installed-programs/bat"
}

# Puts a pretend program in front of the real one.
# Argument 1: its name. Argument 2: its code.
replace_command() {
  rm -f "$FAKE_MACHINE/commands/$1"
  printf '#!/bin/sh\n%s\n' "$2" >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Prints the package that add saved for bat on one platform, or null.
# Argument 1: the platform.
package_saved_for_bat() {
  "$TEST_TOOLS/yq/yq" eval ".tools.bat.package.$1" "$DOTFILES_REPO/config/dotfiles/manifest.yml"
}

@test "add doesn't take dpkg's note about a diversion for a package" {
  skip_on_macos
  create_bat_config
  create_bat_command
  # What the real dpkg prints for a file that another package has moved.
  replace_command dpkg 'if [ "$1" = -S ]; then
  echo "diversion by other-package from: /usr/bin/bat"
  echo "diversion by other-package to: /usr/bin/bat.original"
  echo "bat, bat-extras: /usr/bin/bat"
fi'
  dotyard add bat
  assert_same_text "bat" "$(package_saved_for_bat debian)"
}

@test "add doesn't take winget's message for a package" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "" "" "No installed package found matching input criteria."
exit 1'
  dotyard add bat
  assert_same_text "null" "$(package_saved_for_bat windows)"
}

@test "add saves the Id that winget lists" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "Name Id          Version" "------------------------" "bat  sharkdp.bat 1.0"'
  dotyard add bat
  assert_same_text "sharkdp.bat" "$(package_saved_for_bat windows)"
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

@test "remove refuses a required tool, except with --force" {
  create_bat_config
  dotyard add bat
  dotyard link git
  awk '{ print } $0 == "[[required]]" { print "bat" }' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard remove bat
  assert_exit_code 1
  assert_contains "$stderr" "required"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  run --separate-stderr dotyard remove --force bat
  assert_exit_code 0
  assert_same_text "" "$(tools_in_config required)"
}
