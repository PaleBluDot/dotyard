#!/usr/bin/env bats
#
# dotyard update gets the newest commits of the dotfiles repo.

load ../fake-machine

setup() {
  create_fake_machine
}

# Gives the dotfiles repo an origin with one commit it doesn't have yet.
create_new_commit_on_origin() {
  local origin_folder="$FAKE_MACHINE/origin"
  cp -R "$DOTFILES_REPO" "$origin_folder"
  echo "*.log" >>"$origin_folder/config/git/ignore"
  git -C "$origin_folder" add .
  commit_in_repo "$origin_folder" "feat: a new commit on origin"
  git -C "$DOTFILES_REPO" remote add origin "$origin_folder"
  git -C "$DOTFILES_REPO" fetch --quiet origin
  git -C "$DOTFILES_REPO" branch --quiet --set-upstream-to \
    "origin/$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
}

@test "update pulls new commits" {
  create_new_commit_on_origin
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_contains "$(cat "$DOTFILES_REPO/config/git/ignore")" "*.log"
}

@test "update --dry-run shows new commits but doesn't pull them" {
  create_new_commit_on_origin
  local commit_before
  commit_before="$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_same_text "$commit_before" "$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
}

@test "update runs the hooks of the tools in dotyard.conf, and no others" {
  local hooks_folder="$FAKE_HOME/.config/dotyard/hooks" tool
  dotyard link git
  mkdir -p "$hooks_folder"
  for tool in git fd; do
    # Single quotes: the hook has to fill these in, not this test.
    echo 'echo "$DOTYARD_TOOL hook ran for $DOTYARD_COMMAND"' >"$hooks_folder/$tool.sh"
  done
  chmod -R go-w "$FAKE_HOME/.config/dotyard"
  create_new_commit_on_origin
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "git hook ran for update"
  assert_not_contains "$output" "fd hook ran"
}

@test "update without an upstream fails with a message" {
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "no upstream"
}
