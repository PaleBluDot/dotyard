#!/usr/bin/env bats
#
# Help and version: every command explains itself.

load ../fake-machine

# For list_commands. This file only defines functions.
# shellcheck source=src/core/command-table.sh
source "$PROJECT_FOLDER/src/core/command-table.sh"

setup() {
  create_fake_machine
}

@test "--help shows every command" {
  run --separate-stderr dotyard --help
  assert_exit_code 0
  assert_same_text "" "$stderr"
  local command_name
  for command_name in $(list_commands); do
    assert_contains "$output" "$command_name"
  done
}

@test "every command has its own help, on stdout" {
  local command_name
  for command_name in $(list_commands); do
    run --separate-stderr dotyard "$command_name" --help
    assert_exit_code 0
    assert_same_text "" "$stderr"
    local text_of_help="$output"
    # The short form gives the same text.
    run --separate-stderr dotyard "$command_name" -h
    assert_exit_code 0
    assert_same_text "$text_of_help" "$output"
    # The setup screen is started with "dotyard" alone, so its help doesn't
    # start with a command name.
    if [[ $command_name == interactive ]]; then
      assert_contains "$output" "Interactive setup"
    else
      assert_contains "$output" "dotyard $command_name"
    fi
  done
}

@test "-h shows the same overview as --help, and both write nothing" {
  local files_before text_of_help
  files_before="$(find "$FAKE_HOME")"
  text_of_help="$(dotyard --help)"
  assert_contains "$text_of_help" "Getting started:"
  assert_contains "$text_of_help" "Maintenance:"
  run --separate-stderr dotyard -h
  assert_exit_code 0
  assert_same_text "$text_of_help" "$output"
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "--help never runs the command it is given with" {
  run --separate-stderr dotyard link git --force --help
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "dotyard link [tool...]"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
}

@test "the help of a command names every flag that completions offer for it" {
  # The two are written in different files: the texts and the command table.
  local command_name flag offered_flags
  # Not "source <(...)": Bash 3.2 reads nothing from that.
  eval "$(dotyard gen-completions bash)"
  for command_name in $(list_commands); do
    run --separate-stderr dotyard "$command_name" --help
    offered_flags="$(_dotyard_list_choices "$command_name" --)"
    for flag in $offered_flags; do
      case "$flag" in
        # These work for every command.
        --verbose | --help) ;;
        # The texts use the short form.
        --dry-run) assert_contains "$output" "-d" ;;
        *) assert_contains "$output" "$flag" ;;
      esac
    done
  done
}

@test "there is no help command, and the error says what to use" {
  run --separate-stderr dotyard help
  assert_exit_code 2
  assert_contains "$stderr" "dotyard --help"
}

@test "help for an unknown command is an error" {
  run --separate-stderr dotyard no-such-command --help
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
  local long_form_output="$output"
  run --separate-stderr dotyard -V
  assert_exit_code 0
  assert_same_text "$long_form_output" "$output"
  # Short flags combine. -v only adds messages on stderr.
  run --separate-stderr dotyard -vV
  assert_exit_code 0
  assert_same_text "$long_form_output" "$output"
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "the dotyard file in a clone of the repo runs without a build" {
  # The other tests use the built file. This one runs the file people start
  # from a clone, which may load the rest of dotyard from src/.
  DOTYARD_PROGRAM="$PROJECT_FOLDER/dotyard"
  run --separate-stderr dotyard --help
  assert_exit_code 0
  assert_contains "$output" "Usage: dotyard"
}
