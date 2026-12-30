#!/usr/bin/env bats
#
# dotyard init: cloning a dotfiles repo, making a new one, and using one that is
# there. The test dotfiles repo is what gets cloned, from its folder.

load ../fake-machine

setup() {
  create_fake_machine
  # A machine that has no dotfiles repo yet.
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  # git needs a name for the first commit of a new repo.
  printf '[user]\n  name = Tester\n  email = tester@example.com\n' >"$FAKE_HOME/.gitconfig"
}

# Checks the place of the repo that dotyard remembers.
# Argument 1: the place, as it is written in dotyard.conf.
assert_remembered_repo() {
  run --separate-stderr dotyard config get repo
  assert_exit_code 0
  assert_same_text "$1" "$output"
}

@test "init clones a repo, remembers it, and the other commands use it" {
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "run: dotyard setup"
  assert_same_text "$(git -C "$DOTFILES_REPO" rev-parse HEAD)" "$(git -C "$FAKE_HOME/dotfiles" rev-parse HEAD)"
  assert_remembered_repo "~/dotfiles"
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_contains "$output" "starship"
}

@test "init clones into the folder after --path" {
  run --separate-stderr dotyard init "$DOTFILES_REPO" --path "$FAKE_HOME/code/my dotfiles"
  assert_exit_code 0
  assert_remembered_repo "~/code/my dotfiles"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard list tools
  assert_contains "$output" "starship"
}

@test "init uses the login of gh for owner/repo" {
  mkdir -p "$FAKE_MACHINE/github/someone"
  cp -R "$DOTFILES_REPO" "$FAKE_MACHINE/github/someone/dots"
  ln -s "$TESTS_FOLDER/fake-commands/gh" "$FAKE_MACHINE/commands/gh"
  touch "$FAKE_MACHINE/gh-is-logged-in"
  run --separate-stderr dotyard init someone/dots
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh repo clone someone/dots"
  assert_remembered_repo "~/dotfiles"
}

@test "init starts the setup screen when there is a terminal" {
  skip_without_terminal_support
  # The repo has its own, and setup would ask about replacing this one.
  rm "$FAKE_HOME/.gitconfig"
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "starship"
  assert_remembered_repo "~/dotfiles"
}

@test "init without an address makes a new repo with one commit" {
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_contains "$output" "dotyard add"
  assert_same_text "config/.gitkeep" "$(git -C "$FAKE_HOME/dotfiles" ls-tree -r --name-only HEAD)"
  assert_same_text "1" "$(git -C "$FAKE_HOME/dotfiles" rev-list --count HEAD)"
  assert_same_text "" "$(git -C "$FAKE_HOME/dotfiles" status --porcelain)"
  assert_same_text "" "$(git -C "$FAKE_HOME/dotfiles" remote)"
  assert_remembered_repo "~/dotfiles"
}

@test "add, link, status and setup work in a repo that init made" {
  dotyard init
  run --separate-stderr dotyard status
  assert_exit_code 0
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_same_text "$FAKE_HOME/dotfiles/config/bat" "$(readlink "$FAKE_HOME/.config/bat")"
  assert_file_text "$FAKE_HOME/dotfiles/config/bat/config" "--style=plain"
  # link puts a link back that is gone.
  rm "$FAKE_HOME/.config/bat"
  run --separate-stderr dotyard link bat
  assert_exit_code 0
  assert_same_text "$FAKE_HOME/dotfiles/config/bat" "$(readlink "$FAKE_HOME/.config/bat")"
  run --separate-stderr dotyard status
  assert_exit_code 0
  assert_contains "$output" "bat"
  assert_remembered_repo "~/dotfiles"
}

@test "setup works in a repo that init made" {
  skip_without_terminal_support
  dotyard init
  run dotyard_with_answer "" setup
  assert_exit_code 0
  assert_contains "$output" "dotyard add <tool>"
  mkdir "$FAKE_HOME/.config/bat"
  dotyard add bat
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' setup
  assert_exit_code 0
  assert_contains "$output" "bat"
}

@test "init still makes the repo when git has no name to commit with" {
  printf '[user]\n  useConfigOnly = true\n' >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_contains "$stderr" "first commit"
  assert_remembered_repo "~/dotfiles"
}

@test "init --path uses a repo that is there and changes nothing in it" {
  local files_before
  files_before="$(find "$DOTFILES_REPO" ! -path "*/.git/*")"
  run --separate-stderr dotyard init --path "$DOTFILES_REPO/"
  assert_exit_code 0
  assert_remembered_repo "$DOTFILES_REPO"
  assert_same_text "$files_before" "$(find "$DOTFILES_REPO" ! -path "*/.git/*")"
  assert_repo_unchanged
}

@test "init never changes a folder that is already there" {
  mkdir "$FAKE_HOME/dotfiles"
  echo "mine" >"$FAKE_HOME/dotfiles/notes"
  local home_before arguments
  home_before="$(describe_home_and_repo)"
  for arguments in "" "$DOTFILES_REPO" "--force" "$DOTFILES_REPO --force" "--path $FAKE_HOME/dotfiles"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard init $arguments
    assert_exit_code 1
    assert_contains "$stderr" "nothing changed"
    assert_same_text "$home_before" "$(describe_home_and_repo)"
  done
}

@test "init doesn't write through a broken link or into an empty folder" {
  ln -s "$FAKE_HOME/somewhere" "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard init
  assert_exit_code 1
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_nothing_at "$FAKE_HOME/somewhere"
  mkdir "$FAKE_HOME/empty"
  run --separate-stderr dotyard init "$DOTFILES_REPO" --path "$FAKE_HOME/empty"
  assert_exit_code 1
  assert_same_text "" "$(ls -A "$FAKE_HOME/empty")"
}

@test "a second init doesn't switch to another repo by itself" {
  dotyard init --path "$DOTFILES_REPO"
  run --separate-stderr dotyard init
  assert_exit_code 1
  assert_contains "$stderr" "--path"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_remembered_repo "$DOTFILES_REPO"
}

@test "a failed clone leaves nothing behind" {
  run --separate-stderr dotyard init "$FAKE_MACHINE/no-such-repo"
  assert_exit_code 1
  assert_contains "$stderr" "couldn't clone"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$FAKE_HOME/.config/dotyard/dotyard.conf"
}

@test "a clone that fails halfway stays, and init says to remove it" {
  # git can download this repo, but writing its files fails.
  echo "* filter=broken" >"$DOTFILES_REPO/.gitattributes"
  git -C "$DOTFILES_REPO" add .gitattributes
  commit_in_repo "$DOTFILES_REPO" "test: use a filter"
  printf '[filter "broken"]\n  smudge = false\n  required = true\n' >>"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "the repo in ~/dotfiles is incomplete"
  assert_contains "$stderr" "Remove that folder"
  assert_not_contains "$stderr" "couldn't clone"
  if [[ ! -d $FAKE_HOME/dotfiles/.git ]]; then
    fail_test "expected the incomplete clone to stay"
  fi
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init says to remove the new folder when git init fails" {
  # A pretend git that can't make a repo.
  printf '#!/bin/sh\nexit 1\n' >"$FAKE_MACHINE/commands/git"
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard init
  assert_exit_code 1
  assert_contains "$stderr" "the repo in ~/dotfiles is incomplete"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init --dry-run changes nothing" {
  local home_before
  home_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard init --dry-run
  assert_exit_code 0
  assert_contains "$output" "dry run"
  run --separate-stderr dotyard init "$DOTFILES_REPO" --dry-run
  assert_exit_code 0
  assert_same_text "$home_before" "$(describe_home_and_repo)"
}

@test "init refuses an address with a password, and doesn't log it" {
  run --separate-stderr dotyard init "https://me:secret-word@example.com/dots.git"
  assert_exit_code 2
  assert_not_contains "$stderr" "secret-word"
  assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-word"
}

@test "init refuses addresses with a login, a command or a token in them" {
  local address
  for address in "HTTPS://secret-word@example.com/dots" "Http://me:secret-word@example.com/dots" \
    "ssh://me:secret-word@example.com/dots" "ext::sh -c secret-word/x" \
    "https://example.com/dots?token=secret-word"; do
    run --separate-stderr dotyard init "$address"
    assert_exit_code 2
    assert_not_contains "$output$stderr" "secret-word"
  done
  assert_nothing_at "$FAKE_HOME/dotfiles"
}

@test "init doesn't show a password when it gets too many words" {
  run --separate-stderr dotyard init "https://me:secret-word@example.com/dots" more
  assert_exit_code 2
  assert_contains "$stderr" "init takes one address"
  assert_not_contains "$output$stderr" "secret-word"
}

@test "messages on the terminal have no password in them" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO="/https://me:secret-word@example.com/dots")
  run --separate-stderr dotyard list aliases
  assert_exit_code 1
  assert_contains "$stderr" "example.com/dots"
  assert_not_contains "$stderr" "secret-word"
}

@test "init --path starts the setup screen without a warning about --path" {
  skip_without_terminal_support
  rm "$FAKE_HOME/.gitconfig"
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' init --path "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "starship"
  assert_not_contains "$output" "--path has no effect"
}

@test "init saves the full path of a relative DOTYARD_REPO" {
  cd "$FAKE_MACHINE"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=dotfiles)
  run --separate-stderr dotyard init
  assert_exit_code 0
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  assert_remembered_repo "$DOTFILES_REPO"
}

@test "a slash at the end of DOTYARD_REPO gives no warning" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO="$DOTFILES_REPO/")
  run --separate-stderr dotyard init --path "$DOTFILES_REPO"
  assert_exit_code 0
  assert_same_text "" "$stderr"
}

@test "init stops without yq, before older settings get lost" {
  FAKE_PATH="${FAKE_PATH/"$TEST_TOOLS/yq:"/}"
  mkdir -p "$FAKE_HOME/.config/dotyard"
  printf 'required:\n  - git\n' >"$FAKE_HOME/.config/dotyard/config.yml"
  # The pretend curl can't download yq.
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "dotyard needs yq to go on"
  assert_contains "$stderr" "dotyard init --path"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init doesn't replace the setting of a repo that isn't there now" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[settings]]\nrepo = /mnt/drive/dotfiles\n' >"$DOTYARD_CONFIG_FILE"
  local address
  for address in "" "$DOTFILES_REPO"; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard init $address
    assert_exit_code 1
    assert_contains "$stderr" "/mnt/drive/dotfiles"
    assert_contains "$stderr" "--path"
    assert_nothing_at "$FAKE_HOME/dotfiles"
    assert_remembered_repo "/mnt/drive/dotfiles"
  done
}

@test "a mistake in dotyard.conf isn't reported as a missing repo" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[settings]]\nrepoo = ~/code/dotfiles\n' >"$DOTYARD_CONFIG_FILE"
  local command_name
  for command_name in setup status link update init; do
    run --separate-stderr dotyard "$command_name"
    assert_exit_code 1
    assert_contains "$stderr" "run dotyard doctor"
    assert_not_contains "$output$stderr" "dotyard init"
  done
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "unknown key repoo"
  assert_not_contains "$output$stderr" "dotyard init"
}

@test "init says so when DOTYARD_REPO names another folder" {
  EXTRA_ENVIRONMENT=()
  run --separate-stderr dotyard init --path "$FAKE_HOME/other"
  assert_exit_code 0
  assert_contains "$stderr" "DOTYARD_REPO is set to $DOTFILES_REPO"
}

@test "without a dotfiles repo, setup explains what to do" {
  local arguments
  for arguments in "" setup; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard $arguments
    assert_exit_code 0
    assert_same_text "" "$stderr"
    assert_contains "$output" "dotyard init <git address or owner/repo>"
  done
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "without a dotfiles repo, commands that need one say to run init" {
  local command_line
  for command_line in link "link git" unlink "unlink git" "add git" "remove git" "list tools" \
    "list aliases" "list functions" status update doctor wipe "backup $FAKE_HOME/backup"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $command_line
    assert_exit_code 1
    assert_contains "$stderr" "doesn't know where your dotfiles repo is
  It is on this machine:  dotyard init --path <folder>"
  done
  # Nothing was cloned or made.
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$FAKE_HOME/Projects"
}
