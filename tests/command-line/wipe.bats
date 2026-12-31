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
  assert_contains "$output" "this stays:"
  assert_contains "$output" "fd: not all of its links and system files could be removed"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
}

# Runs wipe and types the right name.
run_wipe() {
  run dotyard_with_answer "$(short_hostname)" wipe
}

@test "wipe also undoes a tool that was archived with git" {
  skip_without_terminal_support
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link fd
  mkdir "$DOTFILES_REPO/archive"
  mv "$DOTFILES_REPO/config/fd" "$DOTFILES_REPO/archive/fd"
  run_wipe
  assert_exit_code 0
  assert_contains "$output" "packages that dotyard installed: fd (fd-find)"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
}

@test "wipe also undoes a tool that is gone from the repo and dotyard.conf" {
  skip_without_terminal_support
  dotyard link fd starship
  rm -r "$DOTFILES_REPO/config/fd"
  printf '%s\n' "[[tools]]" "starship" >"$DOTYARD_CONFIG_FILE"
  run_wipe
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
  assert_nothing_at "$FAKE_HOME/.config/fd"
}

@test "wipe removes a package once the one that needs it is gone, whatever the order" {
  skip_without_terminal_support
  dotyard link fd starship
  mkdir "$FAKE_MACHINE/needed-by"
  echo starship >"$FAKE_MACHINE/needed-by/fd-find"
  run_wipe
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/starship"
}

@test "wipe names a package that another package needs, instead of saying done" {
  skip_without_terminal_support
  dotyard link fd
  "$FAKE_MACHINE/commands/apt" -o none install -y my-own-package
  mkdir "$FAKE_MACHINE/needed-by"
  echo my-own-package >"$FAKE_MACHINE/needed-by/fd-find"
  run_wipe
  assert_exit_code 1
  assert_contains "$output" "fd: the package fd-find, because other packages need it"
  assert_not_contains "$output" "wipe: done"
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
}

@test "wipe keeps the package of a required tool, also when it was installed for another one" {
  skip_without_terminal_support
  dotyard link --required starship
  # As after a rename: the record has the older name of the tool.
  sed 's/^starship /older-name /' "$FAKE_HOME/.local/state/dotyard/package-managers" >"$FAKE_MACHINE/new-record"
  cp "$FAKE_MACHINE/new-record" "$FAKE_HOME/.local/state/dotyard/package-managers"
  run_wipe
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/installed-packages/starship" ""
}

@test "wipe names a .bak next to a real file that replaced the link" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  rm "$FAKE_HOME/.gitconfig"
  echo "newer" >"$FAKE_HOME/.gitconfig"
  run_wipe
  assert_exit_code 0
  assert_contains "$output" "from before dotyard, and they stay: ~/.gitconfig.bak"
  assert_file_text "$FAKE_HOME/.gitconfig" "newer"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "wipe leaves the user's own .bak of a tool that was never linked, and names it" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  # This puts git in dotyard.conf too, because it is installed.
  dotyard link starship
  assert_contains "$(tools_in_config tools)" "git"
  run_wipe
  assert_exit_code 0
  assert_contains "$output" "from before dotyard, and they stay: ~/.gitconfig.bak"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "after a change of backup_suffix, wipe names every .bak and leaves it" {
  skip_without_terminal_support
  mkdir -p "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link git fd
  dotyard config set backup_suffix .old
  rm "$FAKE_HOME/.config/fd"
  run_wipe
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
  assert_contains "$output" "from before dotyard, and they stay: ~/.config/fd.bak, ~/.gitconfig.bak"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own"
}

@test "wipe ends when the record of packages can't be written" {
  skip_without_terminal_support
  dotyard link fd starship
  printf '#!/bin/sh\ncase "$*" in *package-managers) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  # Stops dotyard after a minute. --foreground lets it ask its question on the terminal.
  printf '#!/bin/sh\nexec timeout --foreground 60 %s "$@"\n' "$TEST_BASH" >"$FAKE_MACHINE/bash-with-time-limit"
  chmod 755 "$FAKE_MACHINE/commands/mv" "$FAKE_MACHINE/bash-with-time-limit"
  TEST_BASH="$FAKE_MACHINE/bash-with-time-limit"
  run_wipe
  assert_exit_code 0
  assert_contains "$output" "can't write ~/.local/state/dotyard/package-managers"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/starship"
  assert_nothing_at "$FAKE_HOME/.config/fd"
}
