#!/usr/bin/env bats
#
# The setup screen, which dotyard alone opens: choosing tools with a pretend gum and
# with numbered lists, the summary and its question, the progress, and leaving.
#
# The test dotfiles repo has the tools fd, git and starship, in that order. git is
# always installed, so it is on from the start. The screens are: the tools, the
# required tools and the login shell, where Enter keeps bash. The repo has no themes.

load ../fake-machine

setup() {
  skip_without_terminal_support
  create_fake_machine
}

# Puts the pretend gum on the fake machine.
# Arguments: what the user does on each screen. See tests/fake-commands/gum.
use_pretend_gum() {
  ln -s "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "$@" >"$FAKE_MACHINE/gum-answers"
}

# Fails when the last run changed a file or called the package manager to install or
# remove something.
# Argument 1: describe_home_and_repo from before the run.
assert_nothing_changed() {
  assert_same_text "$1" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
  assert_not_contains "$(cat "$COMMAND_LOG")" " remove "
}

@test "with gum: installs what is picked, after one yes" {
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "This will happen:"
  assert_contains "$output" "install:             fd"
  assert_contains "$output" "[1/2] fd: installed and linked"
  assert_contains "$output" "set up: fd, git"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_same_text "fd git" "$(tools_in_config tools)"
  # Enter on the list of required tools, with nothing checked, picks none.
  assert_same_text "" "$(tools_in_config required)"
}

@test "with gum: the list can be filtered, shows the state, and has the used tools ticked" {
  use_pretend_gum "leave"
  run dotyard_with_answer ""
  assert_exit_code 0
  local gum_calls
  gum_calls="$(cat "$FAKE_MACHINE/gum-log")"
  assert_contains "$gum_calls" "gum filter --no-limit"
  assert_contains "$gum_calls" "--selected git       installed -- "
  assert_contains "$gum_calls" "fd        not installed"
}

@test "with an old gum: a list without a filter, with the used tools ticked" {
  touch "$FAKE_MACHINE/gum-is-old"
  use_pretend_gum "leave"
  run dotyard_with_answer ""
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "gum choose --no-limit"
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--selected git       installed -- "
}

@test "with gum: a tool that is switched off is removed" {
  dotyard link fd
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "unlink and remove:   fd"
  assert_contains "$output" "unlinked: fd"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "without gum: numbers switch tools on" {
  # 1 = fd, Enter = done, Enter = none required, Enter = bash, y = go on.
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "[x] git"
  assert_contains "$output" "not installed"
  assert_contains "$output" "set up: fd, git"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "answering no changes nothing, also on a new machine without dotyard.conf" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run dotyard_with_answer $'1\n\n\n\nn'
  assert_exit_code 0
  assert_contains "$output" "This will happen:"
  assert_contains "$output" "Nothing changed."
  assert_nothing_changed "$files_before"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "answering no leaves dotyard.conf and the installed tools as they were" {
  dotyard link fd
  # Installed outside dotyard. Going on would add it to dotyard.conf.
  cp "$FAKE_MACHINE/installed-programs/fdfind" "$FAKE_MACHINE/installed-programs/starship"
  : >"$COMMAND_LOG"
  local files_before
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer n
  assert_exit_code 0
  assert_contains "$output" "unlink and remove:   fd"
  # dotyard didn't install it, so its package would stay.
  assert_contains "$output" "only unlink:         starship"
  assert_nothing_changed "$files_before"
}

@test "leaving gum on any list changes nothing" {
  local files_before
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "leave"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of required tools.
  printf '%s\n' "git fd" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of login shells.
  printf '%s\n' "git fd" "keep" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
}

@test "without gum: q or Escape leaves, and changes nothing" {
  local files_before leaving_answer
  files_before="$(describe_home_and_repo)"
  for leaving_answer in $'1\nq' $'1\n\nq' $'1\n\n\nq' $'1\n\e'; do
    run dotyard_with_answer "$leaving_answer"
    assert_exit_code 0
    assert_contains "$output" "Cancelled; nothing changed."
    assert_nothing_changed "$files_before"
  done
}

@test "a tool that fails doesn't stop the others, and is named at the end" {
  # A file where fd's config folder would have to go, and no to replacing it.
  echo "my own" >"$FAKE_HOME/.config/fd"
  use_pretend_gum "git starship fd" "keep" "keep"
  run dotyard_with_answer $'y\nn'
  assert_exit_code 1
  assert_contains "$output" "set up: git, starship"
  assert_contains "$output" "failed: fd"
  assert_file_text "$FAKE_HOME/.config/fd" "my own"
}

@test "progress is a bar on a normal terminal, and plain lines without colours" {
  use_pretend_gum "git fd" "keep" "keep"
  EXTRA_ENVIRONMENT=(TERM=xterm)
  run dotyard_with_answer "" --dry-run
  assert_exit_code 0
  assert_contains "$output" "[##########----------] 2/2 git ..."

  printf '%s\n' "git fd" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer "" --dry-run --no-color
  assert_exit_code 0
  assert_contains "$output" "[2/2] git ..."
  assert_not_contains "$output" "[####"
}
