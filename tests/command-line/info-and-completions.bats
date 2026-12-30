#!/usr/bin/env bats
#
# dotyard info, and the completions for bash. The scripts for zsh and fish are
# only checked for their names here: the test images don't have those shells.

load ../fake-machine

setup() {
  create_fake_machine
}

# Presses Tab at the end of a command line, with the completions loaded.
# Arguments: the words on the line. The last one is the word being typed.
# Prints: what is offered, on one line.
complete_words() {
  COMP_WORDS=("$@")
  COMP_CWORD=$(($# - 1))
  _dotyard
  echo "${COMPREPLY[*]-}"
}

@test "info shows where everything is and writes nothing" {
  local files_before
  files_before="$(find "$FAKE_HOME" "$DOTFILES_REPO")"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "0.0.0-dev"
  assert_contains "$output" "$DOTFILES_REPO/config/dotfiles/manifest.yml"
  assert_contains "$output" "~/.config/dotyard/config.yml  (not there)"
  assert_contains "$output" "~/.local/state/dotyard/dotyard.log  (not there)"
  assert_contains "$output" "DOTYARD_REPO=$DOTFILES_REPO"
  assert_contains "$output" "DOTYARD_REPO_URL  (not set)"
  assert_same_text "$files_before" "$(find "$FAKE_HOME" "$DOTFILES_REPO")"
}

@test "info works without a dotfiles repo" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "not found"
}

@test "info uses the settings, and doesn't make the log file they name" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  printf 'settings:\n  log_file: ~/my-logs/dotyard.log\n  backup_suffix: .old\n' >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "~/my-logs/dotyard.log  (not there)"
  assert_contains "$output" "<name>.old"
  assert_nothing_at "$FAKE_HOME/my-logs"
}

@test "info hides the password in a URL" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO_URL=https://someone:very-secret@example.com/dotfiles.git)
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "https://***@example.com/dotfiles.git"
  assert_not_contains "$output" "very-secret"
}

@test "gen-completions refuses other shells" {
  run --separate-stderr dotyard gen-completions
  assert_exit_code 2
  run --separate-stderr dotyard gen-completions tcsh
  assert_exit_code 2
  assert_contains "$stderr" "tcsh"
}

@test "every completion script has every command, and writes nothing" {
  local files_before shell_name command_name
  files_before="$(find "$FAKE_HOME")"
  for shell_name in bash zsh fish; do
    run --separate-stderr dotyard gen-completions "$shell_name"
    assert_exit_code 0
    assert_same_text "" "$stderr"
    for command_name in interactive link unlink add remove list status update \
      doctor backup restore wipe info gen-completions; do
      assert_contains "$output" "$command_name"
    done
  done
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "bash completes commands, flags, tools and folders" {
  eval "$(dotyard gen-completions bash)"
  assert_same_text "unlink update" "$(complete_words dotyard u)"
  assert_same_text "--force" "$(complete_words dotyard link --f)"
  assert_same_text "--required" "$(complete_words dotyard link --r)"
  assert_same_text "" "$(complete_words dotyard unlink --r)"
  assert_same_text "git starship fd" "$(complete_words dotyard link "")"
  assert_same_text "starship" "$(complete_words dotyard --dry-run link git s)"
  assert_same_text "bash zsh fish" "$(complete_words dotyard gen-completions "")"
  assert_same_text "" "$(complete_words dotyard wipe "")"
  assert_same_text "$DOTFILES_REPO/config" "$(complete_words dotyard backup "$DOTFILES_REPO/c")"
}
