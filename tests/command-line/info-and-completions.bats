#!/usr/bin/env bats
#
# dotyard info, and the completions for bash, zsh and fish. The tests for zsh and
# fish are skipped where that shell isn't installed: only the Debian image has
# both.

load ../fake-machine

# For list_commands. This file only defines functions.
# shellcheck source=src/core/command-table.sh
source "$PROJECT_FOLDER/src/core/command-table.sh"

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

# Loads the completions in zsh or fish, and asks what they offer.
# Argument 1: the shell. Argument 2: code for that shell.
# Prints: what the code prints.
run_in_other_shell() {
  local shell_name="$1" shell_code="$2"
  dotyard gen-completions "$shell_name" >"$FAKE_MACHINE/completions"
  # The completions run "dotyard list tools", so dotyard has to be on PATH.
  env -i HOME="$FAKE_HOME" DOTYARD_REPO="$DOTFILES_REPO" TERM=dumb \
    COMPLETIONS_FILE="$FAKE_MACHINE/completions" \
    PATH="$(dirname "$DOTYARD_PROGRAM"):$FAKE_PATH" \
    "$shell_name" -c "$shell_code"
}

# Skips a test when a shell isn't installed. Argument 1: the shell.
skip_without_shell() {
  if ! command -v "$1" >/dev/null; then
    skip "$1 isn't installed here"
  fi
}

@test "info shows where everything is and writes nothing" {
  local files_before
  files_before="$(find "$FAKE_HOME" "$DOTFILES_REPO")"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "0.0.0-dev"
  assert_contains "$output" "  manifests:       $FAKE_MACHINE/program/manifests
"
  assert_contains "$output" "  tools:           $DOTFILES_REPO/config
"
  assert_contains "$output" "~/.config/dotyard/dotyard.conf  (not there)"
  assert_contains "$output" "~/.local/state/dotyard/dotyard.log  (not there)"
  assert_contains "$output" "DOTYARD_REPO=$DOTFILES_REPO"
  assert_same_text "$files_before" "$(find "$FAKE_HOME" "$DOTFILES_REPO")"
  assert_file_text "$JOURNAL" ""
}

@test "info works without a dotfiles repo" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "not found"
}

@test "info works without config/, the manifests and dotyard.conf" {
  local files_before
  rm -r "$DOTFILES_REPO/config" "$FAKE_MACHINE/program/manifests"
  files_before="$(find "$FAKE_HOME" "$DOTFILES_REPO")"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "  manifests:       not found"
  assert_contains "$output" "  tools:           $DOTFILES_REPO/config  (not there)
"
  assert_contains "$output" "  settings:        ~/.config/dotyard/dotyard.conf  (not there)"
  assert_same_text "$files_before" "$(find "$FAKE_HOME" "$DOTFILES_REPO")"
  assert_file_text "$JOURNAL" ""
}

@test "info uses the settings, and doesn't make the log file they name" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  printf '[[settings]]\nlog_file = ~/my-logs/dotyard.log\nbackup_suffix = .old\n' >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_contains "$output" "~/my-logs/dotyard.log  (not there)"
  assert_contains "$output" "<name>.old"
  assert_nothing_at "$FAKE_HOME/my-logs"
}

@test "info says once that there is a settings file with a mistake in it" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  echo "[[settings]" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard info
  assert_exit_code 0
  assert_same_text "[ERROR] dotyard.conf has an error, so it wasn't loaded and nothing was changed; run dotyard doctor to see what is wrong" "$stderr"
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
    for command_name in $(list_commands); do
      assert_contains "$output" "$command_name"
    done
  done
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "bash completes commands, flags and tools, and leaves folders to Bash" {
  eval "$(dotyard gen-completions bash)"
  assert_same_text "unlink update" "$(complete_words dotyard u)"
  assert_same_text "--force" "$(complete_words dotyard link --f)"
  assert_same_text "--required" "$(complete_words dotyard link --r)"
  assert_same_text "" "$(complete_words dotyard unlink --r)"
  assert_same_text "fd git starship" "$(complete_words dotyard link "")"
  assert_same_text "starship" "$(complete_words dotyard --dry-run link git s)"
  assert_same_text "fix fd git starship" "$(complete_words dotyard doctor "")"
  assert_same_text "bash zsh fish" "$(complete_words dotyard gen-completions "")"
  assert_same_text "" "$(complete_words dotyard wipe "")"
  assert_same_text "get set print path" "$(complete_words dotyard config "")"
  assert_same_text "shell" "$(complete_words dotyard config set sh)"
  assert_same_text "" "$(complete_words dotyard config print sh)"
  # Bash puts a name on the line as it is, so only names that a tool can have are offered.
  mkdir "$FAKE_HOME/.config/my-tool.2" "$FAKE_HOME/.config/my tool" "$FAKE_HOME/.config/my;touch x" \
    "$FAKE_HOME/.config/my\$(touch x)" "$FAKE_HOME/.config/my-"
  assert_same_text "my-tool.2" "$(HOME="$FAKE_HOME" complete_words dotyard add "my")"
  assert_same_text "" "$(complete_words dotyard init --path "$DOTFILES_REPO/c")"
  # With nothing to offer, dirnames makes Bash look for folders.
  assert_same_text "" "$(complete_words dotyard backup "$DOTFILES_REPO/c")"
  assert_same_text "complete -o dirnames -F _dotyard dotyard" "$(complete -p dotyard)"
}

@test "fish completes commands, flags and tools" {
  skip_without_shell fish
  mkdir "$FAKE_HOME/.config/my-tool" "$FAKE_HOME/.config/my;touch x"
  # shellcheck disable=SC2016  # fish fills these in
  run run_in_other_shell fish '
    source $COMPLETIONS_FILE
    for command_line in "dotyard add my" "dotyard unl" "dotyard link " "dotyard link --req" "dotyard gen-completions z" "dotyard config g" "dotyard config get sh"
      complete --do-complete $command_line
    end'
  assert_exit_code 0
  # fish sorts what it offers, and puts a tab before the explanation.
  local tab=$'\t'
  assert_same_text "my-tool
unlink${tab}remove tools and their links
fd
git
starship
--required${tab}link: also mark the tools as required
zsh
get
shell" "$output"
}

@test "zsh completes commands, flags and tools" {
  skip_without_shell zsh
  # _describe and compadd only work while Tab is pressed. These stand-ins print
  # the list they are given: their last argument is its name.
  # shellcheck disable=SC2016  # zsh fills these in
  run run_in_other_shell zsh '
    compdef() { : }
    _describe() { print -l -- "${(@P)@[-1]}" }
    compadd() { print -l -- "${(@P)@[-1]}" }
    source $COMPLETIONS_FILE
    # Presses Tab after these words. The last one is the word being typed.
    press_tab() { words=("$@"); CURRENT=$#; PREFIX="$@[-1]"; _dotyard }
    press_tab dotyard link ""
    press_tab dotyard gen-completions ""
    press_tab dotyard config set ""
    press_tab dotyard link --
    press_tab dotyard ""'
  assert_exit_code 0
  assert_contains "$output" "fd
git
starship
bash
zsh
fish
repo
shell"
  assert_contains "$output" "--dry-run:"
  assert_contains "$output" "--required:link: also mark the tools as required"
  assert_contains "$output" "unlink:remove tools and their links"
}
