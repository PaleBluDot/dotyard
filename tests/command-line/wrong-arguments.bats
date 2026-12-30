#!/usr/bin/env bats
#
# Wrong commands, flags and names: exit code 2, a message on stderr, and
# nothing changed. Exit code 1 means the command was right but it failed.

load ../fake-machine

setup() {
  create_fake_machine
}

# Runs dotyard with wrong arguments and checks that it refuses them.
# Argument 1: a part of the expected message. The rest: the arguments.
assert_refused() {
  local expected_message="$1"
  shift
  run --separate-stderr dotyard "$@"
  assert_exit_code 2
  assert_contains "$stderr" "$expected_message"
  assert_not_contains "$output" "[ERROR]"
}

@test "an unknown command is refused before anything is written" {
  assert_refused "unknown command: no-such-command" no-such-command
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
  # Not even a log.
  assert_nothing_at "$FAKE_HOME/.local/state/dotyard"
}

@test "unknown flags are refused before anything is written" {
  assert_refused "unknown flag: --no-such-flag" link --no-such-flag
  # One wrong letter among the short flags.
  assert_refused "unknown flag: -x" link -dx git
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "commands from old versions say what to use now" {
  assert_refused "dotyard link" install git
  assert_refused "dotyard unlink" uninstall git
  assert_refused "dotyard setup" interactive
}

@test "unknown tools are refused" {
  assert_refused "unknown tool: no-such-tool" link no-such-tool
  assert_refused "unknown tool: no-such-tool" unlink no-such-tool
  assert_refused "unknown tool: no-such-tool" status no-such-tool
}

@test "one unknown tool stops the whole link before it starts" {
  assert_refused "unknown tool: no-such-tool" link git no-such-tool
  assert_nothing_at "$FAKE_HOME/.gitconfig"
}

@test "a wrong number of arguments is refused" {
  assert_refused "at most one tool" status git fd
  assert_refused "at most one tool" doctor git fd
  assert_refused "add needs a tool name" add
  assert_refused "remove needs a tool name" remove
  assert_refused "archive needs a tool name" archive
  assert_refused "link --required needs the tools" link --required
  assert_refused "wipe takes no tool names" wipe git
  assert_refused "usage: dotyard list" list
  assert_refused "unknown list: no-such-list" list no-such-list
  assert_refused "setup takes no arguments" setup git
  assert_refused "init takes one address" init one/repo two/repos
  assert_refused "--path needs a folder" init --path
}

@test "flags work before and after the command" {
  run --separate-stderr dotyard --dry-run link git
  assert_exit_code 0
  assert_contains "$output" "dry run"
  run --separate-stderr dotyard link git --dry-run
  assert_exit_code 0
  assert_contains "$output" "dry run"
}

@test "list tools prints only names, on stdout" {
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_same_text "fd
git
starship" "$output"
}

@test "without a config folder the error says what to run" {
  rm -r "$DOTFILES_REPO/config"
  run --separate-stderr dotyard status
  assert_exit_code 1
  assert_contains "$stderr" "isn't a git repo with a config/ folder in it; correct it"
}

@test "one failed tool doesn't stop the others, and the exit code is 1" {
  # A real folder is in the way of fd, so only fd fails.
  mkdir "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard link fd git
  assert_exit_code 1
  assert_contains "$output" "failed: fd"
  assert_contains "$stderr" "real folder"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}
