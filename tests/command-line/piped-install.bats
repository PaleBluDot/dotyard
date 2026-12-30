#!/usr/bin/env bats
#
# Installing with "curl ... | bash": dotyard reaches Bash through a pipe, puts
# itself in ~/.local/share/dotyard and links its command. A pretend git makes
# the clone, so nothing is downloaded.

load ../fake-machine

setup() {
  create_fake_machine
  if [[ $TESTING_LAUNCHER == true ]]; then
    skip "the launcher needs src/ next to it, so only the built file can be piped"
  fi
}

# Puts a pretend git in front of the real one. "git clone" makes a folder with
# a .git folder and a dotyard file, as a real clone would.
create_fake_git() {
  cat >"$FAKE_MACHINE/commands/git" <<'EOF'
#!/bin/sh
echo "git $*" >>"$(dirname "$0")/../command-log"
if [ "$1" = clone ]; then
  # The folder to make is the last argument.
  for clone_folder in "$@"; do :; done
  mkdir -p "$clone_folder/.git"
  echo "# pretend dotyard" >"$clone_folder/dotyard"
fi
EOF
  chmod 755 "$FAKE_MACHINE/commands/git"
}

# Runs dotyard the way "curl ... | bash" does. Arguments: the ones for dotyard.
# shellcheck disable=SC2120  # "run" passes arguments, which shellcheck can't see
pipe_dotyard_into_bash() {
  env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" TERM=dumb LANG=C \
    "$TEST_BASH" -s -- "$@" <"$DOTYARD_PROGRAM"
}

@test "a piped install puts dotyard in ~/.local and links the command" {
  create_fake_git
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$output" "dotyard is installed"
  assert_contains "$(cat "$COMMAND_LOG")" "git clone"
  assert_same_text "$FAKE_HOME/.local/share/dotyard/dotyard" \
    "$(readlink "$FAKE_HOME/.local/bin/dotyard")"
}

@test "a second piped install updates the first one" {
  create_fake_git
  pipe_dotyard_into_bash
  : >"$COMMAND_LOG"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "pull"
  assert_not_contains "$(cat "$COMMAND_LOG")" "git clone"
}

@test "a piped install doesn't replace another dotyard" {
  create_fake_git
  mkdir -p "$FAKE_HOME/.local/bin"
  echo "my own" >"$FAKE_HOME/.local/bin/dotyard"
  run --separate-stderr pipe_dotyard_into_bash
  assert_exit_code 1
  assert_contains "$stderr" "already exists"
  assert_file_text "$FAKE_HOME/.local/bin/dotyard" "my own"
  assert_nothing_at "$FAKE_HOME/.local/share/dotyard"
}

@test "a piped install with --dry-run installs nothing" {
  create_fake_git
  run --separate-stderr pipe_dotyard_into_bash --dry-run
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.local/share/dotyard"
  assert_nothing_at "$FAKE_HOME/.local/bin/dotyard"
}
