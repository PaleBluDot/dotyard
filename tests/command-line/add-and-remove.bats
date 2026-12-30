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

@test "add and remove leave the old script's manifest.yml alone, and write no section" {
  # bat's own manifest and the defaults fit, so there is nothing to write.
  local config_before
  dotyard link git
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  create_bat_config
  dotyard add bat
  assert_same_text "" "$(git -C "$DOTFILES_REPO" status --porcelain config/dotfiles)"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat."
  dotyard remove bat
  assert_repo_unchanged
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"
}

@test "add writes the link that the manifest doesn't have, and remove takes it away" {
  # The manifest of mise links one file, so the whole folder has to be written.
  mkdir "$FAKE_HOME/.config/mise"
  echo "my own" >"$FAKE_HOME/.config/mise/other-file"
  run --separate-stderr dotyard add mise
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/mise" mise
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise.link]]
folder = ~/.config/mise"
  run --separate-stderr dotyard remove mise
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/mise/other-file" "my own"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise.link]]"
}

@test "add doesn't leave a guess for a package that link would install" {
  mkdir "$FAKE_HOME/.config/my-own-tool"
  echo "my own" >"$FAKE_HOME/.config/my-own-tool/settings"
  run --separate-stderr dotyard add my-own-tool
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[my-own-tool.package]]"
  dotyard link my-own-tool || true
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y my-own-tool"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install my-own-tool"
  run --separate-stderr dotyard remove my-own-tool
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/my-own-tool/settings" "my own"
}

@test "remove leaves a package section and names it" {
  create_bat_config
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[bat.package]]\napt = my-bat\nbrew = my-bat\n' >"$DOTYARD_CONFIG_FILE"
  dotyard add bat
  run --separate-stderr dotyard remove bat
  assert_exit_code 0
  assert_contains "$stderr" "left [[bat.package]] in dotyard.conf"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]
apt = my-bat
brew = my-bat"
}

@test "add refuses a tool that wouldn't be linked here, and changes nothing" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[bat.link]]\nconfig = ~/.batrc\n' >"$DOTYARD_CONFIG_FILE"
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

@test "add puts the config back when the link can't be made" {
  create_bat_config
  replace_command ln 'exit 1'
  local force_flag
  for force_flag in "" --force; do
    # Not quoted on purpose: without the flag there is no argument.
    run --separate-stderr dotyard add $force_flag bat
    assert_exit_code 1
    assert_contains "$stderr" "put back what was at ~/.config/bat"
    assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
    # Nothing is left next to it, such as bat.bak.
    assert_same_text "$FAKE_HOME/.config/bat" "$(echo "$FAKE_HOME/.config/bat"*)"
    assert_repo_unchanged
  done
}

@test "add --force that can't link keeps the copy when the repo had one already" {
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  replace_command ln 'exit 1'
  run --separate-stderr dotyard add --force fd
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_file_text "$DOTFILES_REPO/config/fd/ignore" "my own"
}

@test "add --force keeps a single file that is linked already" {
  echo "my own" >"$FAKE_HOME/.config/my-tool.toml"
  dotyard add my-tool.toml
  run --separate-stderr dotyard add --force my-tool.toml
  assert_contains "$stderr" "already linked"
  assert_file_text "$DOTFILES_REPO/config/my-tool.toml" "my own"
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
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_contains "$output$stderr" "detected package on debian: bat (apt)"
  # bat's manifest has that package already.
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]"
}

@test "add doesn't take winget's message for a package" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "" "" "No installed package found matching input criteria."
exit 1'
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_not_contains "$output$stderr" "detected package"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]"
}

@test "add saves the Id that winget lists" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "Name Id          Version" "------------------------" "bat  someone.bat 1.0"'
  dotyard add bat
  # Another package than the one in bat's manifest, so it has to be saved.
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]
winget = someone.bat"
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

@test "add never takes in a folder that has the dotfiles repo in it" {
  create_bat_config
  mv "$DOTFILES_REPO" "$FAKE_HOME/.config/bat/my-dotfiles"
  DOTFILES_REPO="$FAKE_HOME/.config/bat/my-dotfiles"
  run --separate-stderr dotyard add --force bat
  assert_exit_code 1
  assert_contains "$stderr" "your dotfiles repo is in ~/.config/bat"
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_repo_unchanged
}
