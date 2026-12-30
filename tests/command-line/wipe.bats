#!/usr/bin/env bats
#
# dotyard wipe undoes everything, but only after the hostname was typed.

load ../fake-machine

setup() {
  create_fake_machine
}

# The name wipe asks for: the hostname without its domain.
short_hostname() {
  uname -n | cut -d. -f1
}

# Sets up the three tools, git as a required one, and dotyard's own link.
set_up_tools() {
  dotyard link --required git
  dotyard link fd starship
  mkdir -p "$FAKE_HOME/.local/bin"
  ln -s "$DOTYARD_PROGRAM" "$FAKE_HOME/.local/bin/dotyard"
}

@test "a wrong hostname changes nothing" {
  skip_without_terminal_support
  set_up_tools
  local files_before
  files_before="$(describe_home_and_repo)"
  run dotyard_with_answer "not-$(short_hostname)" wipe
  assert_exit_code 1
  assert_contains "$output" "nothing changed"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "no terminal to type on changes nothing" {
  set_up_tools
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard wipe
  assert_exit_code 1
  assert_contains "$stderr" "nothing changed"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "the right hostname removes links and packages, not the repo or dotyard.conf" {
  skip_without_terminal_support
  set_up_tools
  : >"$COMMAND_LOG"
  run dotyard_with_answer "$(short_hostname)" wipe
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
  assert_nothing_at "$FAKE_HOME/.local/bin/dotyard"
  assert_nothing_at "$FAKE_MACHINE/installed-programs/fdfind"
  assert_repo_unchanged
  # dotyard.conf stays, so "dotyard link" can set up the same tools again.
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd starship" "$(tools_in_config tools)"
  # git is required, so its package stays.
  assert_not_contains "$(cat "$COMMAND_LOG")" "remove -y git"
}

@test "wipe leaves a package that dotyard didn't install, and doesn't name it" {
  skip_without_terminal_support
  "$FAKE_MACHINE/commands/apt" -o none install -y fd-find
  dotyard link fd starship
  run dotyard_with_answer "$(short_hostname)" wipe
  assert_exit_code 0
  assert_contains "$output" "packages that dotyard installed: starship (starship)"
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
  assert_nothing_at "$FAKE_MACHINE/installed-packages/starship"
  assert_nothing_at "$FAKE_HOME/.config/fd"
}

@test "wipe goes on when a link can't be removed, and says which tool it was" {
  skip_without_terminal_support
  set_up_tools
  printf '#!/bin/sh\ncase "$*" in *.config/fd) exit 1 ;; esac\nexec /bin/rm "$@"\n' >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run dotyard_with_answer "$(short_hostname)" wipe
  assert_exit_code 1
  assert_contains "$output" "with problems: fd (links)"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
}
