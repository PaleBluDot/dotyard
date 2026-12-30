#!/usr/bin/env bats
#
# dotyard and the old dotfiles script can be used next to each other: dotyard
# doesn't read that script's DOTFILES_* variables or pass them on, and doesn't
# run its hooks. Only the user's hooks for dotyard still get the old names.

load ../fake-machine

setup() {
  create_fake_machine
}

@test "DOTFILES variables in the environment change nothing" {
  EXTRA_ENVIRONMENT=(DOTFILES=/wrong DOTFILES_TOOLS=/wrong DOTFILES_CONFIG=/wrong
    DOTFILES_REPO=/wrong DOTFILES_PLATFORM=wrong)
  run --separate-stderr dotyard status git
  assert_exit_code 0
  assert_not_contains "$output" "wrong"
  assert_contains "$output" "source:   config/git/gitconfig"
}

@test "dotyard gives no DOTFILES variables to the programs it runs" {
  dotyard link fd
  dotyard unlink fd
  # The pretend package manager ran, and wrote down the names it saw.
  assert_contains "$(cat "$COMMAND_LOG")" "install"
  assert_file_text "$FAKE_MACHINE/old-variables-log" ""
}

@test "a hook still gets the old names" {
  mkdir -p "$FAKE_HOME/.config/dotyard/hooks"
  chmod 755 "$FAKE_HOME/.config/dotyard/hooks"
  # Single quotes: the hook has to fill these in, not this test.
  echo 'echo "hook of $DOTFILES_TOOL in $DOTFILES during $DOTFILES_COMMAND"' \
    >"$FAKE_HOME/.config/dotyard/hooks/git.sh"
  chmod 644 "$FAKE_HOME/.config/dotyard/hooks/git.sh"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "hook of git in $DOTFILES_REPO during link"
}

@test "the old script's hooks in the dotfiles repo don't run" {
  mkdir "$DOTFILES_REPO/config/dotfiles/hooks"
  echo 'echo "the old hook ran"' >"$DOTFILES_REPO/config/dotfiles/hooks/git.sh"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_not_contains "$output" "the old hook ran"
}

@test "dotyard writes nothing in the old script's folders" {
  dotyard link git
  assert_nothing_at "$FAKE_HOME/.config/dotfiles"
  assert_nothing_at "$FAKE_HOME/.local/state/dotfiles"
  assert_nothing_at "$FAKE_HOME/.local/bin/dotfiles"
}
