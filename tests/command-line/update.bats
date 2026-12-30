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

@test "update without an upstream fails with a message" {
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "no upstream"
}
