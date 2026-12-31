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

@test "update clones your repos and goes on after a font that fails, before the last hooks" {
  local hook_file="$FAKE_HOME/.config/dotyard/hooks/git.sh"
  create_new_commit_on_origin
  git clone --quiet "$DOTFILES_REPO" "$FAKE_MACHINE/me/notes"
  printf '%s\n' "[[tools]]" git "[[fonts]]" "nerd = FiraCode" "[[repos]]" \
    "file://$FAKE_MACHINE/me/notes = ~/notes" >"$DOTYARD_CONFIG_FILE"
  mkdir "${hook_file%/*}"
  printf '%s\n' "# run: last" 'ls "$HOME/notes" >"$HOME/seen-by-hook"' >"$hook_file"
  # A desktop. The pretend curl has no fonts.
  EXTRA_ENVIRONMENT+=(WAYLAND_DISPLAY=wayland-0)
  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/notes"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "update: failed: font FiraCode"
  assert_contains "$output" "cloned into ~/notes"
  assert_contains "$(cat "$FAKE_HOME/seen-by-hook")" "config"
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
  git -C "$DOTFILES_REPO" remote add origin "$FAKE_MACHINE/origin"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "no upstream"
}

@test "update says how to put a repo online that is only on this computer" {
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "only on this computer, so there is nothing to pull"
  assert_not_contains "$stderr" "upstream"
  # The two commands in the message.
  git init --quiet --bare "$FAKE_MACHINE/origin"
  git -C "$DOTFILES_REPO" remote add origin "$FAKE_MACHINE/origin"
  git -C "$DOTFILES_REPO" push --quiet -u origin HEAD
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "up to date"
}

@test "update hides a login in the message of a git fetch that fails" {
  create_new_commit_on_origin
  cat >"$FAKE_MACHINE/commands/git" <<'EOF'
#!/bin/sh
# A pretend git that can't fetch. Anything else goes to the real one.
case " $* " in *" fetch "*)
  echo "fatal: unable to access 'https://me:very-secret@example.com/dotfiles.git/'" >&2
  exit 128
  ;;
esac
exec /usr/bin/git "$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "unable to access 'https://example.com/dotfiles.git/'"
  assert_not_contains "$output$stderr" "very-secret"
}

@test "update needs the server only once, so git can't print its address again" {
  create_new_commit_on_origin
  # A pretend git that takes the origin away once it was fetched.
  cat >"$FAKE_MACHINE/commands/git" <<EOF
#!/bin/sh
case " \$* " in *" fetch "*)
  /usr/bin/git "\$@" || exit
  exec mv "$FAKE_MACHINE/origin" "$FAKE_MACHINE/origin-away"
  ;;
esac
exec /usr/bin/git "\$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "pulled 1 commit(s)"
  assert_contains "$(cat "$DOTFILES_REPO/config/git/ignore")" "*.log"
  # Nothing to do the second time.
  mv "$FAKE_MACHINE/origin-away" "$FAKE_MACHINE/origin"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "up to date"
}

@test "update puts your own commits on top of the new ones and keeps other changes" {
  # git needs a name for a commit that it makes again.
  EXTRA_ENVIRONMENT+=("GIT_COMMITTER_NAME=Tester" "GIT_COMMITTER_EMAIL=tester@example.com")
  create_new_commit_on_origin
  echo "my own" >"$DOTFILES_REPO/config/fd/ignore"
  git -C "$DOTFILES_REPO" add .
  commit_in_repo "$DOTFILES_REPO" "feat: my own commit"
  echo "not committed" >>"$DOTFILES_REPO/config/starship/starship.toml"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_same_text "feat: my own commit
feat: a new commit on origin" "$(git -C "$DOTFILES_REPO" log -2 --format=%s)"
  assert_contains "$(cat "$DOTFILES_REPO/config/starship/starship.toml")" "not committed"
}

@test "update says how to go on after a conflict" {
  EXTRA_ENVIRONMENT+=("GIT_COMMITTER_NAME=Tester" "GIT_COMMITTER_EMAIL=tester@example.com")
  create_new_commit_on_origin
  echo "my own" >>"$DOTFILES_REPO/config/git/ignore"
  git -C "$DOTFILES_REPO" add .
  commit_in_repo "$DOTFILES_REPO" "feat: my own commit"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "git rebase --continue"
  # The same after a second update.
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "a git rebase is in progress"
  assert_contains "$stderr" "rebase --continue"
  assert_contains "$stderr" "rebase --abort"
  assert_not_contains "$stderr" "upstream"
  git -C "$DOTFILES_REPO" rebase --abort
  assert_contains "$(cat "$DOTFILES_REPO/config/git/ignore")" "my own"
}

@test "update fails and names the files when uncommitted changes conflict" {
  create_new_commit_on_origin
  echo "my own" >>"$DOTFILES_REPO/config/git/ignore"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "your uncommitted changes don't fit"
  assert_contains "$stderr" "config/git/ignore"
  assert_contains "$stderr" "stash drop"
  assert_not_contains "$output" "[SUCCESS] repo:"
  assert_contains "$(git -C "$DOTFILES_REPO" stash show --patch)" "+my own"
}

@test "update fails when its branch is gone from the server" {
  create_new_commit_on_origin
  dotyard update
  local branch_name prune
  branch_name="$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
  git -C "$FAKE_MACHINE/origin" branch --quiet --move "$branch_name" new-name
  # With prune, git also deletes its own copy of the branch.
  for prune in false true; do
    git -C "$DOTFILES_REPO" config fetch.prune "$prune"
    run --separate-stderr dotyard update
    assert_exit_code 1
    assert_contains "$stderr" "origin/$branch_name is gone from the server"
    assert_not_contains "$output" "up to date"
  done
}

@test "update fails when git can't list the new commits" {
  create_new_commit_on_origin
  printf '#!/bin/sh\ncase " $* " in *" log "*) exit 128 ;; esac\nexec /usr/bin/git "$@"\n' >"$FAKE_MACHINE/commands/git"
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "couldn't compare your repo with origin/"
  assert_not_contains "$output" "up to date"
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

# Runs dotyard update, and checks that it stops before it changes the links or
# pulls. Argument 1: a part of the message.
assert_update_stops_before_pull() {
  local commit_before
  commit_before="$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "$1"
  assert_contains "$stderr" "didn't pull"
  assert_same_text "$commit_before" "$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$(tools_in_config tools)" "fd"
}

@test "update doesn't pull when files of an archived tool would stay behind" {
  dotyard link fd
  archive_fd_on_origin
  echo "very-secret" >"$DOTFILES_REPO/config/fd/token"
  assert_update_stops_before_pull "config/fd/token"
  # An ignored file too: the pull can take its ignore rule away.
  mkdir "$DOTFILES_REPO/.git/info"
  echo "token" >"$DOTFILES_REPO/.git/info/exclude"
  assert_update_stops_before_pull "config/fd/token"
  assert_file_text "$DOTFILES_REPO/config/fd/token" "very-secret"
}

@test "update doesn't pull when a system file of an archived tool was changed" {
  dotyard link fd
  archive_fd_on_origin
  echo "changed" >"$FAKE_MACHINE/system-file"
  printf '\n[[fd.link]]\nfolder = ~/.config/fd\nignore = %s\n' "$FAKE_MACHINE/system-file" >>"$DOTYARD_CONFIG_FILE"
  assert_update_stops_before_pull "$FAKE_MACHINE/system-file (differs"
}

@test "update leaves a tool alone that was archived and brought back here" {
  local origin_folder="$FAKE_MACHINE/origin"
  archive_fd_on_origin
  dotyard update
  mv "$DOTFILES_REPO/archive/fd" "$DOTFILES_REPO/config/fd"
  dotyard link fd
  echo "*.log" >>"$origin_folder/config/git/ignore"
  git -C "$origin_folder" add .
  commit_in_repo "$origin_folder" "feat: a new commit on origin"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$(tools_in_config tools)" "fd"
}

@test "update names an archived folder that is in the way of the pull" {
  dotyard link fd
  archive_fd_on_origin
  # Archived here too, and not committed.
  dotyard archive --force fd
  echo "only here" >>"$DOTFILES_REPO/archive/fd/ignore"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "archive/fd is in the new commits too"
  assert_contains "$(cat "$DOTFILES_REPO/archive/fd/ignore")" "only here"
}

@test "update doesn't forget a backup that an earlier update couldn't put back" {
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link fd
  archive_fd_on_origin
  # A pretend mv that can't put the backup back.
  printf '#!/bin/sh\ncase "$*" in *fd.bak*) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  # The second one finds no link any more, only the backup.
  for _ in first second; do
    run --separate-stderr dotyard update
    assert_exit_code 1
    assert_contains "$stderr" "your backup is still at ~/.config/fd.bak"
    assert_contains "$(tools_in_config tools)" "fd"
  done
  rm "$FAKE_MACHINE/commands/mv"
  mv "$FAKE_HOME/.config/fd.bak" "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_not_contains "$(tools_in_config tools)" "fd"
}
