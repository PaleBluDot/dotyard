#!/usr/bin/env bats
#
# Help and version: every command explains itself.

load ../fake-machine

setup() {
  create_fake_machine
}

readonly ALL_COMMANDS="link unlink add remove update wipe status doctor list help interactive"

@test "help shows every command" {
  run --separate-stderr dotyard help
  assert_exit_code 0
  assert_same_text "" "$stderr"
  local command_name
  for command_name in $ALL_COMMANDS; do
    assert_contains "$output" "$command_name"
  done
}

@test "every command has its own help, on stdout" {
  local command_name
  for command_name in $ALL_COMMANDS; do
    run --separate-stderr dotyard help "$command_name"
    assert_exit_code 0
    assert_same_text "" "$stderr"
    # The setup screen is started with "dotyard" alone, so its help doesn't
    # start with a command name.
    if [[ $command_name == interactive ]]; then
      assert_contains "$output" "Interactive setup"
    else
      assert_contains "$output" "dotyard $command_name"
    fi
  done
}

@test "help for an unknown command is an error" {
  run --separate-stderr dotyard help no-such-command
  assert_exit_code 2
  assert_contains "$stderr" "no-such-command"
}

@test "--version prints one line and writes nothing" {
  local files_before
  files_before="$(find "$FAKE_HOME")"
  run --separate-stderr dotyard --version
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_same_text 1 "${#lines[@]}"
  assert_contains "$output" "dotyard "
  # Not even a log.
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "the dotyard file in a clone of the repo runs without a build" {
  # The other tests use the built file. This one runs the file people start
  # from a clone, which may load the rest of dotyard from src/.
  DOTYARD_PROGRAM="$PROJECT_FOLDER/dotyard"
  run --separate-stderr dotyard help
  assert_exit_code 0
  assert_contains "$output" "Usage: dotyard"
}
