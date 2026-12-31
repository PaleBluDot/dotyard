#!/usr/bin/env bats
#
# The user's own repos, from [[repos]] in dotyard.conf: cloning them, and never touching
# a folder that is there. The repos are small ones on the fake machine.

load ../fake-machine

setup() {
  create_fake_machine
  ln -s "$TESTS_FOLDER/fake-commands/gh" "$FAKE_MACHINE/commands/gh"
  # The pretend gh serves the repos in this folder.
  create_repo me/website
  create_repo me/notes
  WEBSITE_ADDRESS="file://$FAKE_MACHINE/github/me/website"
  NOTES_ADDRESS="file://$FAKE_MACHINE/github/me/notes"
}

# Makes a repo with two commits. Argument 1: owner/repo.
create_repo() {
  local repo_folder="$FAKE_MACHINE/github/$1"
  mkdir -p "$repo_folder"
  git init --quiet --template= "$repo_folder"
  echo "$1" >"$repo_folder/README"
  git -C "$repo_folder" add README
  commit_in_repo "$repo_folder" "feat: first"
  git -C "$repo_folder" -c user.name=Tester -c user.email=tester@example.com \
    -c commit.gpgsign=false commit --quiet --allow-empty -m "feat: second"
}

# Writes a dotyard.conf with git as its only tool, and lines under [[repos]].
# Arguments: the lines.
write_config_with_repos() {
  printf '%s\n' "[[tools]]" "git" "[[repos]]" "$@" >"$DOTYARD_CONFIG_FILE"
}

@test "repos: link clones what isn't there, with all commits, and only once" {
  write_config_with_repos "$WEBSITE_ADDRESS = ~/code/website" "$NOTES_ADDRESS = ~/notes"
  # An empty folder is no obstacle.
  mkdir "$FAKE_HOME/notes"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/code/website/README" "me/website"
  assert_file_text "$FAKE_HOME/notes/README" "me/notes"
  assert_same_text "2" "$(git -C "$FAKE_HOME/notes" rev-list --count HEAD)"

  # New work of the user, and a new commit on the server: neither is touched.
  echo "my work" >"$FAKE_HOME/notes/README"
  echo "newer" >"$FAKE_MACHINE/github/me/notes/README"
  git -C "$FAKE_MACHINE/github/me/notes" add README
  commit_in_repo "$FAKE_MACHINE/github/me/notes" "feat: third"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$output" "cloning it"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "repos: owner/repo uses the login of gh" {
  touch "$FAKE_MACHINE/gh-is-logged-in"
  write_config_with_repos "me/website = ~/code/website"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh repo clone me/website $FAKE_HOME/code/website"
  assert_file_text "$FAKE_HOME/code/website/README" "me/website"
}

@test "repos: owner/repo without gh is an https address of GitHub" {
  write_config_with_repos "me/website = ~/code/website"
  run --separate-stderr dotyard link --dry-run
  assert_exit_code 0
  assert_contains "$output" "git clone -- https://github.com/me/website.git $FAKE_HOME/code/website"
  assert_nothing_at "$FAKE_HOME/code"
}

@test "repos: a folder in the way is named and left alone, and the others are cloned" {
  mkdir -p "$FAKE_HOME/code/website"
  echo "my own" >"$FAKE_HOME/code/website/file"
  ln -s /nowhere "$FAKE_HOME/link"
  git clone --quiet "$FAKE_MACHINE/github/me/notes" "$FAKE_HOME/other"
  write_config_with_repos "$WEBSITE_ADDRESS = ~/code/website" \
    "$WEBSITE_ADDRESS/ = ~/link" "file://$FAKE_MACHINE/github/me/website.git = ~/other" \
    "$NOTES_ADDRESS = ~/notes"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$stderr" "not cloned, because ~/code/website is something else; left it alone"
  assert_contains "$stderr" "not cloned, because ~/link is something else; left it alone"
  assert_contains "$stderr" "not cloned, because ~/other is something else; left it alone"
  assert_same_text "file" "$(ls -A "$FAKE_HOME/code/website")"
  assert_file_text "$FAKE_HOME/other/README" "me/notes"
  assert_file_text "$FAKE_HOME/notes/README" "me/notes"
}

@test "repos: a clone from another address of the same repo counts" {
  git clone --quiet "$FAKE_MACHINE/github/me/website" "$FAKE_HOME/website"
  git -C "$FAKE_HOME/website" remote set-url origin https://github.com/someone/fork.git
  git -C "$FAKE_HOME/website" remote add upstream git@github.com:me/website.git
  write_config_with_repos "me/website = ~/website"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$stderr" "something else"
}

@test "repos: one that fails doesn't stop the others, and is in the exit code" {
  write_config_with_repos "file://$FAKE_MACHINE/github/me/gone = ~/gone" "$NOTES_ADDRESS = ~/notes"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "me/gone: cloning it failed. Is it private?"
  assert_nothing_at "$FAKE_HOME/gone"
  assert_file_text "$FAKE_HOME/notes/README" "me/notes"
}

@test "repos: nothing is cloned into the dotfiles repo" {
  write_config_with_repos "$NOTES_ADDRESS = $DOTFILES_REPO/notes"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "is in your dotfiles repo; choose another folder"
  assert_repo_unchanged
}

@test "repos: unlink and wipe leave them, also inside the clone of a tool" {
  skip_without_terminal_support
  write_config_with_repos "$WEBSITE_ADDRESS = ~/website" "$NOTES_ADDRESS = ~/plugins/mine" \
    "[[git.clone]]" "file://$FAKE_MACHINE/github/me/website = ~/plugins"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/plugins/mine/README" "me/notes"
  echo "my work" >"$FAKE_HOME/plugins/mine/README"

  run --separate-stderr dotyard unlink git
  assert_contains "$stderr" "a repo from [[repos]] is in ~/plugins, so it stays"
  assert_file_text "$FAKE_HOME/plugins/mine/README" "my work"

  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_contains "$output" "keep:    your own repo in ~/website"
  assert_file_text "$FAKE_HOME/website/README" "me/website"
  assert_file_text "$FAKE_HOME/plugins/mine/README" "my work"
}

@test "repos: unlink keeps one inside the clone of a tool after its line is gone" {
  write_config_with_repos "$NOTES_ADDRESS = ~/plugins/mine" \
    "[[git.clone]]" "file://$FAKE_MACHINE/github/me/website = ~/plugins"
  dotyard link
  echo "my work" >"$FAKE_HOME/plugins/mine/new-file"
  printf '%s\n' "[[tools]]" "git" "[[git.clone]]" \
    "file://$FAKE_MACHINE/github/me/website = ~/plugins" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "~/plugins stays, because there is another git repo in it: mine"
  assert_file_text "$FAKE_HOME/plugins/mine/new-file" "my work"
}

@test "repos: one that was cloned halfway is named and left alone" {
  # What is left after a power cut: the address is there, the commits aren't.
  git init --quiet --template= "$FAKE_HOME/website"
  git -C "$FAKE_HOME/website" remote add origin "$WEBSITE_ADDRESS"
  # Here the files aren't there yet.
  git clone --quiet --no-checkout "$NOTES_ADDRESS" "$FAKE_HOME/notes"
  write_config_with_repos "$WEBSITE_ADDRESS = ~/website" "$NOTES_ADDRESS = ~/notes"
  local files_before
  files_before="$(ls -AR "$FAKE_HOME/website" "$FAKE_HOME/notes")"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$stderr" "~/website isn't complete: cloning it was stopped halfway, or the repo is still empty"
  assert_contains "$stderr" "~/notes isn't complete"
  assert_same_text "$files_before" "$(ls -AR "$FAKE_HOME/website" "$FAKE_HOME/notes")"
}

# Makes git clone fail with a message, for addresses at example.com.
# Argument 1: the message.
make_git_clone_fail() {
  local real_git
  real_git="$(command -v git)"
  cat >"$FAKE_MACHINE/commands/git" <<EOF
#!/bin/bash
if [[ " \$* " == *" clone "*"https://example.com/"* ]]; then
  echo "\$*" >>"$FAKE_MACHINE/failed-clones"
  echo "fatal: unable to access 'https://example.com/': $1" >&2
  exit 128
fi
exec "$real_git" "\$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/git"
}

@test "repos: without a network it stops after the first one" {
  local message
  write_config_with_repos "https://example.com/me/one = ~/one" "https://example.com/me/two = ~/two" \
    "$NOTES_ADDRESS = ~/notes"
  for message in "Could not resolve host: example.com" \
    "Failed to connect to example.com port 443 after 132045 ms: Couldn't connect to server"; do
    make_git_clone_fail "$message"
    rm -f "$FAKE_MACHINE/failed-clones"
    run --separate-stderr dotyard link
    assert_exit_code 1
    assert_contains "$stderr" "me/one: the server can't be reached. Check your network"
    assert_same_text "1" "$(grep -c . "$FAKE_MACHINE/failed-clones")"
    assert_nothing_at "$FAKE_HOME/notes"
  done
}

@test "repos: after a server that refuses it goes on" {
  make_git_clone_fail "Failed to connect to example.com port 443 after 3 ms: Couldn't connect to server"
  write_config_with_repos "https://example.com/me/one = ~/one" "$NOTES_ADDRESS = ~/notes"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "me/one: cloning it failed. Is it private?"
  assert_file_text "$FAKE_HOME/notes/README" "me/notes"
}

@test "repos: link with a tool leaves the repos alone" {
  write_config_with_repos "$NOTES_ADDRESS = ~/notes"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/notes"
}

@test "repos: doctor changes nothing, and doctor fix clones only what isn't there" {
  touch "$FAKE_MACHINE/sudo-needs-no-password"
  write_config_with_repos "$WEBSITE_ADDRESS = ~/website" "$NOTES_ADDRESS = ~/notes"
  dotyard link git
  mkdir "$FAKE_HOME/website"
  echo "my own" >"$FAKE_HOME/website/file"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "not in ~/notes yet (dotyard doctor fix repairs this)"
  assert_contains "$stderr" "~/website is something else; move it, or choose another folder in [[repos]]"
  assert_nothing_at "$FAKE_HOME/notes"

  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$output" "Repaired:"
  assert_file_text "$FAKE_HOME/notes/README" "me/notes"
  assert_same_text "file" "$(ls -A "$FAKE_HOME/website")"
  assert_contains "$stderr" "doctor fix: 1 problem left"
}

@test "repos: doctor fix leaves a clone that isn't complete for the user" {
  local files_before
  git clone --quiet --no-checkout "$NOTES_ADDRESS" "$FAKE_HOME/notes"
  files_before="$(ls -AR "$FAKE_HOME/notes")"
  write_config_with_repos "$NOTES_ADDRESS = ~/notes"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" "~/notes isn't complete"
  assert_same_text "$files_before" "$(ls -AR "$FAKE_HOME/notes")"
}

@test "repos: doctor fix without a network tries one repo" {
  make_git_clone_fail "Could not resolve host: example.com"
  write_config_with_repos "https://example.com/me/one = ~/one" "https://example.com/me/two = ~/two"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_same_text "1" "$(grep -c . "$FAKE_MACHINE/failed-clones")"
  assert_contains "$stderr" "not repaired: repo https://example.com/me/two"
}

@test "repos: two repos in one folder are a mistake" {
  write_config_with_repos "me/website = ~/code" "me/notes = \$HOME/code"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "is in [[repos]] twice; give each repo its own folder"
}

@test "repos: wrong addresses and destinations are mistakes" {
  local wrong_line
  for wrong_line in "website = ~/website" "ext::sh -c id = ~/website" "ext::id/x = ~/website" \
    "--upload-pack=id/x = ~/website" "/tmp/repo = ~/website" "me/website = website" \
    "me/website = ~" "me/website = ~/a/../b"; do
    write_config_with_repos "$wrong_line"
    run --separate-stderr dotyard link
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf has an error"
  done
}

@test "repos: an address with a password is a mistake, and the password isn't shown" {
  local address
  for address in "https://me:secret-word@example.com/me/website" "https://secret-word@example.com/me/website" \
    "ssh://me:secret-word@example.com/me/website"; do
    write_config_with_repos "$address = ~/website"
    run --separate-stderr dotyard doctor
    assert_exit_code 1
    assert_contains "$stderr" "leave the name and password out of the address"
    assert_not_contains "$output$stderr$(cat "$JOURNAL")" "secret-word"
  done
}

@test "repos: a password in a mistyped address isn't shown" {
  local address
  for address in "me:secret-word@example.com:me/website" "https:/me:secret-word@example.com/me/website"; do
    write_config_with_repos "$address = ~/website"
    run --separate-stderr dotyard doctor
    assert_exit_code 1
    assert_contains "$stderr" "the address must be owner/repo or a git address"
    assert_not_contains "$output$stderr$(cat "$JOURNAL")$(cat "$FAKE_HOME"/.local/state/dotyard/*.log)" "secret-word"
  done
}
