#!/usr/bin/env bats
#
# dotyard config: showing and changing the settings in dotyard.conf.

load ../fake-machine

setup() {
  create_fake_machine
  CONF_FILE="$FAKE_HOME/.config/dotyard/dotyard.conf"
}

# Makes a dotyard.conf with comments and a tool in it.
create_conf_file() {
  mkdir -p "$(dirname "$CONF_FILE")"
  printf '%s\n' "# my own comment" "[[settings]]" "# about the shell" "shell = zsh" \
    "" "[[required]]" "git" "" "[[tools]]" "# keep this one" "fd" >"$CONF_FILE"
}

# Checks that config set refuses a setting and leaves dotyard.conf as it is.
# Argument 1: a part of the expected message. The rest: the key and the value.
assert_set_refused() {
  local expected_message="$1" text_before
  shift
  text_before="$(cat "$CONF_FILE")"
  run --separate-stderr dotyard config set "$@"
  assert_exit_code 2
  assert_contains "$stderr" "$expected_message"
  assert_file_text "$CONF_FILE" "$text_before"
}

@test "config set changes one line and keeps the rest" {
  create_conf_file
  run --separate-stderr dotyard config set shell bash
  assert_exit_code 0
  assert_file_text "$CONF_FILE" "# my own comment
[[settings]]
# about the shell
shell = bash

[[required]]
git

[[tools]]
# keep this one
fd"
}

@test "config set makes dotyard.conf when there is none" {
  run --separate-stderr dotyard config set backup_suffix .old
  assert_exit_code 0
  run --separate-stderr dotyard config get backup_suffix
  assert_exit_code 0
  assert_same_text ".old" "$output"
}

@test "config set keeps the tools and settings of an older dotyard" {
  mkdir -p "$(dirname "$CONF_FILE")"
  printf 'settings:\n  shell: fish\nrequired:\n  - git\n' >"$FAKE_HOME/.config/dotyard/config.yml"
  run --separate-stderr dotyard config set backup_suffix .old
  assert_exit_code 0
  assert_contains "$(cat "$CONF_FILE")" "shell = fish"
  assert_contains "$(cat "$CONF_FILE")" "backup_suffix = .old"
  assert_contains "$(cat "$CONF_FILE")" "
git
"
}

@test "config set doesn't leave old settings behind when it can't read the tools" {
  mkdir -p "$(dirname "$CONF_FILE")"
  printf 'required:\n  - git\n' >"$FAKE_HOME/.config/dotyard/config.yml"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard config set shell zsh
  assert_exit_code 1
  assert_contains "$stderr" "config.yml"
  assert_nothing_at "$CONF_FILE"
}

# Checks that config set stops with the same message in a dry run and in a real one, and
# writes nothing. Argument 1: a part of that message.
assert_set_stops_also_in_dry_run() {
  local dry_run_option
  for dry_run_option in --dry-run ""; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard config set backup_suffix .old $dry_run_option
    assert_exit_code 1
    assert_contains "$stderr" "$1"
    assert_not_contains "$output" "would set"
    assert_nothing_at "$CONF_FILE"
  done
}

@test "with older settings, a dry run of config set stops where the real one does" {
  printf 'required:\n  - git\n' >"$FAKE_HOME/.config/dotyard/config.yml"
  # No repo known yet.
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  assert_set_stops_also_in_dry_run "run: dotyard init --path"
  EXTRA_ENVIRONMENT=()
  echo "this is a mistake" >>"$FAKE_MACHINE/program/manifests/git.conf"
  assert_set_stops_also_in_dry_run "manifests/git.conf"
  rm -r "$FAKE_MACHINE/program/manifests"
  assert_set_stops_also_in_dry_run "install dotyard again"
  # Another folder for the repo doesn't help.
  assert_not_contains "$stderr" "dotyard init"
}

@test "config set refuses unknown keys and wrong values, and names the right ones" {
  create_conf_file
  assert_set_refused "repo shell" colour red
  # From before dotyard stopped doing themes.
  assert_set_refused "unknown setting" theme sea
  assert_set_refused "zsh bash fish" shell tcsh
  assert_set_refused "true or false" check_for_updates maybe
  assert_set_refused "such as .bak" backup_suffix a/b
  assert_set_refused "full path" log_file dotyard.log
  assert_set_refused "dotyard init" repo "$FAKE_HOME"
  assert_set_refused "needs a value" shell ""
  # A second line in the value would be a line of its own in the file.
  assert_set_refused "one \"key = value\" line" log_file "~/log"$'\n'"[[broken"
  assert_set_refused "usage" shell
}

@test "config set repo is used by the next run" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard config set repo "$DOTFILES_REPO"
  assert_exit_code 0
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_contains "$output" "starship"
}

@test "DOTYARD_REPO comes before the repo setting" {
  mkdir -p "$(dirname "$CONF_FILE")"
  printf '[[settings]]\nrepo = ~/somewhere-else\n' >"$CONF_FILE"
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_contains "$output" "starship"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard list tools
  assert_exit_code 1
  assert_contains "$stderr" "somewhere-else"
}

@test "config set --dry-run changes nothing" {
  create_conf_file
  local home_before
  home_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard config set shell bash --dry-run
  assert_exit_code 0
  assert_contains "$output" "dry run"
  assert_same_text "$home_before" "$(describe_home_and_repo)"
}

@test "config set stops at a mistake in dotyard.conf" {
  create_conf_file
  echo "[[broken" >>"$CONF_FILE"
  local text_before
  text_before="$(cat "$CONF_FILE")"
  run --separate-stderr dotyard config set shell bash
  assert_exit_code 1
  assert_file_text "$CONF_FILE" "$text_before"
}

@test "config get, print and path only print" {
  create_conf_file
  local files_before
  files_before="$(find "$FAKE_HOME")"
  run --separate-stderr dotyard config get shell
  assert_exit_code 0
  assert_same_text "zsh" "$output"
  run --separate-stderr dotyard config get log_file
  assert_exit_code 1
  assert_same_text "" "$output"
  run --separate-stderr dotyard config print
  assert_exit_code 0
  assert_contains "$output" "shell = zsh"
  assert_contains "$output" "# log_file: not set"
  run --separate-stderr dotyard config path
  assert_exit_code 0
  assert_same_text "$CONF_FILE" "$output"
  assert_same_text "$files_before" "$(find "$FAKE_HOME")"
}

@test "config refuses other words" {
  run --separate-stderr dotyard config
  assert_exit_code 2
  run --separate-stderr dotyard config remove shell
  assert_exit_code 2
  assert_contains "$stderr" "get <key>"
}
