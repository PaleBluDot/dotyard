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
  connect_to_origin
}

# Gives the dotfiles repo an origin where another machine has archived fd.
archive_fd_on_origin() {
  local origin_folder="$FAKE_MACHINE/origin"
  cp -R "$DOTFILES_REPO" "$origin_folder"
  mkdir "$origin_folder/archive"
  git -C "$origin_folder" mv config/fd archive/fd
  commit_in_repo "$origin_folder" "chore: archive fd"
  connect_to_origin
}

# Makes the origin folder the place that the dotfiles repo pulls from.
connect_to_origin() {
  local origin_folder="$FAKE_MACHINE/origin"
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
@test "update removes the links of a tool that was archived on another machine" {
  dotyard link --required fd
  dotyard link git
  archive_fd_on_origin
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "fd is archived in the new commits"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$DOTFILES_REPO/config/fd"
  assert_same_text "" "$(tools_in_config required)"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}

@test "update --dry-run leaves the links of a tool that was archived elsewhere" {
  dotyard link fd
  archive_fd_on_origin
  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_contains "$output" "dry run, fd is archived in the new commits"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$(tools_in_config tools)" "fd"
}

@test "update doesn't pull when it can't remove the links of an archived tool" {
  dotyard link fd
  archive_fd_on_origin
  # A pretend rm that can't remove the link.
  printf '#!/bin/sh\ncase "$*" in *.config/fd) exit 1 ;; esac\nexec /bin/rm "$@"\n' >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "didn't pull"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$(tools_in_config tools)" "fd"
}
