#!/usr/bin/env bats
#
# What dotyard sends to the system's journal. The logger command is a pretend
# one that writes its arguments to $JOURNAL, so no real journal is touched.

load ../fake-machine

readonly JOURNAL_FOLDER="/run/systemd/journal"

setup() {
  skip_on_macos
  create_fake_machine
}

# One test takes the folder away.
teardown() {
  if [[ $(uname -s) != Darwin ]]; then
    mkdir -p "$JOURNAL_FOLDER"
  fi
}

@test "a run sends its start, its changes and its end" {
  dotyard link fd
  local journal_text
  journal_text="$(cat "$JOURNAL")"
  assert_contains "$(head -n 1 "$JOURNAL")" "--priority user.info -- run started: dotyard link fd"
  assert_contains "$journal_text" "--priority user.notice -- link: fd: linked ~/.config/fd"
  assert_contains "$(tail -n 1 "$JOURNAL")" "--priority user.info -- run finished: link, exit code 0"
  # Every message has dotyard's tag.
  assert_same_text "$(grep -c "" "$JOURNAL")" "$(grep -c -e "--tag dotyard" "$JOURNAL")"
}

@test "a run that changes nothing sends only its start and end" {
  dotyard link fd
  : >"$JOURNAL"
  dotyard link --verbose fd
  assert_same_text 2 "$(grep -c "" "$JOURNAL")"
  assert_not_contains "$(cat "$JOURNAL")" "already"
}

@test "doctor sends no errors of a backup when backup.conf has a mistake" {
  mkdir -p "$DOTFILES_REPO/config/dotyard"
  echo "[[broken]" >"$DOTFILES_REPO/config/dotyard/backup.conf"
  run --separate-stderr dotyard doctor
  assert_contains "$(cat "$JOURNAL")" "user.warning -- doctor: backup.conf has a mistake in it"
  assert_not_contains "$(cat "$JOURNAL")" "nothing was backed up"
}

@test "a failed run sends its warnings and errors" {
  mkdir "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard link fd
  assert_exit_code 1
  assert_contains "$(cat "$JOURNAL")" "--priority user.warning -- link: fd: ~/.config/fd is a real folder"
  assert_contains "$(tail -n 1 "$JOURNAL")" "--priority user.err -- run finished: link, exit code 1"
  : >"$JOURNAL"
  run --separate-stderr dotyard link no-such-tool
  assert_contains "$(cat "$JOURNAL")" "--priority user.err -- link: unknown tool: no-such-tool"
}

@test "a dry run says that it is one, and sends no changes" {
  dotyard link --dry-run git fd
  assert_same_text 2 "$(grep -c "" "$JOURNAL")"
  assert_contains "$(cat "$JOURNAL")" "run started: dotyard link --dry-run git fd"
}

@test "a logger that fails doesn't change the run" {
  rm "$FAKE_MACHINE/commands/logger"
  printf '#!/bin/sh\necho "broken logger"\necho "broken logger" >&2\nexit 1\n' >"$FAKE_MACHINE/commands/logger"
  chmod 755 "$FAKE_MACHINE/commands/logger"
  run --separate-stderr dotyard link git fd
  assert_exit_code 0
  assert_not_contains "$output$stderr" "broken logger"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "fd: linked"
}

@test "without a journal logger isn't called" {
  rmdir "$JOURNAL_FOLDER"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_file_text "$JOURNAL" ""
}

@test "--version sends nothing" {
  dotyard --version
  assert_file_text "$JOURNAL" ""
}

@test "what 1Password's op prints stays out of the journal" {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  echo "no item called private-name" >"$FAKE_MACHINE/op-fails"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  # The user has to see it, and the log file has everything the user sees.
  assert_contains "$stderr" "private-name"
  assert_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "private-name"
  assert_contains "$(cat "$JOURNAL")" "op inject failed"
  assert_not_contains "$(cat "$JOURNAL")" "private-name"
}

@test "a password in a URL stays out of the journal and the log" {
  # Nothing listens on port 1, so cloning fails at once.
  printf '\n[[git.clone]]\nhttps://me:secret-token@127.0.0.1:1/a.git = ~/a\n' >>"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$(cat "$JOURNAL")" "cloning https://127.0.0.1:1/a.git failed"
  assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-token"
}

@test "a password with a slash in a URL stays out of the journal and the log" {
  run --separate-stderr dotyard link "https://me:pa/secret-token@example.com/a" fd
  assert_contains "$(cat "$JOURNAL")" "run started: dotyard link https://example.com/a fd"
  assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-token"
}

@test "a token after the ? in a URL stays out of the journal and the log" {
  run --separate-stderr dotyard link "https://example.com/a?token=secret-token" fd
  assert_contains "$(cat "$JOURNAL")" "run started: dotyard link https://example.com/a fd"
  assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-token"
}

@test "what git fetch prints stays out of the journal" {
  local branch_name
  branch_name="$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
  # An upstream that git knows, at an address where nothing listens.
  git -C "$DOTFILES_REPO" remote add origin "https://127.0.0.1:1/private-name.git"
  git -C "$DOTFILES_REPO" update-ref "refs/remotes/origin/$branch_name" HEAD
  git -C "$DOTFILES_REPO" branch --quiet --set-upstream-to "origin/$branch_name"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "private-name"
  assert_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "private-name"
  assert_contains "$(cat "$JOURNAL")" "git fetch failed"
  assert_not_contains "$(cat "$JOURNAL")" "private-name"
}

@test "a first config, a theme, a backup, a restore and a remove are sent" {
  local theme_folder="$DOTFILES_REPO/config/omarchy/themes/test-theme"
  mkdir -p "$theme_folder" "$DOTFILES_REPO/config/theme/templates" "$DOTFILES_REPO/config/dotyard"
  echo 'background = "#000000"' >"$theme_folder/colors.toml"
  touch "$DOTFILES_REPO/config/theme/tools"
  dotyard link git
  assert_contains "$(cat "$JOURNAL")" "user.notice -- link: new machine: wrote ~/.config/dotyard/dotyard.conf"
  sed -e 's/^# theme = .*/theme = test-theme/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  dotyard link git
  assert_contains "$(cat "$JOURNAL")" "user.notice -- link: theme: rendered"

  mkdir "$FAKE_MACHINE/drive" "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
  printf '[[bat]]\npath = ~/.config/bat\n' >"$DOTFILES_REPO/config/dotyard/backup.conf"
  dotyard backup "$FAKE_MACHINE/drive/laptop"
  assert_contains "$(cat "$JOURNAL")" "user.notice -- backup: backup made"
  dotyard restore "$FAKE_MACHINE/drive/laptop"
  assert_contains "$(cat "$JOURNAL")" "user.notice -- restore: restored"

  dotyard add bat
  dotyard remove bat
  assert_contains "$(cat "$JOURNAL")" "user.notice -- remove: bat: removed config/bat from the repo"
}
