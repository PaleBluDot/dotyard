#!/usr/bin/env bats
#
# dotyard backup and restore, with files of the user only. Files of root are in
# tests/real-packages/backup-with-sudo.bats, because the pretend sudo can't
# change owners.

load ../fake-machine

setup() {
  create_fake_machine
  BACKUP="$FAKE_MACHINE/drive/laptop"
  BACKUP_LIST="$DOTFILES_REPO/config/dotyard/backup.conf"
  mkdir -p "$FAKE_MACHINE/drive" "$FAKE_HOME/.ssh/keys" "$(dirname "$BACKUP_LIST")"
  echo "secret key" >"$FAKE_HOME/.ssh/keys/my key"
  chmod 600 "$FAKE_HOME/.ssh/keys/my key"
  ln -s "keys/my key" "$FAKE_HOME/.ssh/default-key"
  echo "run me" >"$FAKE_HOME/.ssh/script"
  chmod 750 "$FAKE_HOME/.ssh/script"
  chmod 500 "$FAKE_HOME/.ssh/keys"
  chmod 700 "$FAKE_HOME/.ssh"
  cat >"$BACKUP_LIST" <<'EOF'
[[ssh]]
path = ~/.ssh
EOF
}

# bats can't remove a read-only folder that has files in it.
teardown() {
  chmod -R u+w "$FAKE_MACHINE"
}

# Takes the user's files away, as a reinstall does.
remove_ssh_folder() {
  chmod -R u+w "$FAKE_HOME/.ssh"
  rm -r "$FAKE_HOME/.ssh"
}

# Runs the program for SHA256 checksums: macOS has shasum. Arguments: its own.
sha256_program() {
  if command -v sha256sum >/dev/null; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

# Makes SHA256SUMS right again after a test changed the backup, as someone who
# tampers with a backup would.
write_new_checksums() {
  (
    cd "$BACKUP"
    find . -type f ! -path ./SHA256SUMS | while IFS= read -r file_path; do
      sha256_program "$file_path"
    done | LC_ALL=C sort -k 2 >"$FAKE_MACHINE/new-sums"
    cp "$FAKE_MACHINE/new-sums" SHA256SUMS
  )
}

@test "a backup brings files, permissions and links back" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 0
  # Only the warning: no other program complained.
  assert_same_text 1 "$(printf '%s\n' "$stderr" | wc -l | tr -d ' ')"
  assert_contains "$stderr" "plain text"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_same_text "drwx------" "$(ls -ld "$BACKUP" | cut -c1-10)"
  assert_contains "$(cat "$BACKUP/RESTORE.md")" "dotyard restore laptop"
  assert_contains "$(cat "$BACKUP/RESTORE.md")" "git clone <address of your repo> "
  (cd "$BACKUP" && sha256_program -c SHA256SUMS)

  remove_ssh_folder
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo"
}

@test "restore twice changes nothing the second time" {
  dotyard backup "$BACKUP"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$output" "restored 0 files"
  assert_not_contains "$stderr" "skipped"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "dotyard's settings folder is always in the backup" {
  local settings_folder
  settings_folder="$(dirname "$DOTYARD_CONFIG_FILE")"
  mkdir -p "$settings_folder/hooks"
  echo "# my settings" >"$DOTYARD_CONFIG_FILE"
  echo "# my hook" >"$settings_folder/hooks/personal.sh"
  dotyard backup "$BACKUP"
  rm -r "$settings_folder"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_file_text "$DOTYARD_CONFIG_FILE" "# my settings"
  assert_file_text "$settings_folder/hooks/personal.sh" "# my hook"
}

@test "backup and restore make no settings file" {
  dotyard backup "$BACKUP"
  dotyard restore "$BACKUP"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "a mistake in the repo line stops backup and restore, also with a repo in the default folder" {
  dotyard backup "$BACKUP"
  cp -R "$DOTFILES_REPO" "$FAKE_HOME/dotfiles"
  # The = is missing.
  printf '[[settings]]\nrepo ~/mydots\n' >"$DOTYARD_CONFIG_FILE"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  local arguments
  for arguments in "backup $BACKUP-2" "restore $BACKUP"; do
    # shellcheck disable=SC2086  # the command and its folder
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf has a mistake"
    assert_contains "$stderr" "dotyard doctor"
  done
  assert_nothing_at "$BACKUP-2"
}

@test "with another mistake in dotyard.conf, backup and restore go on with one warning" {
  printf '[[settings]]\nrepo = %s\nno-such-setting = 1\n' "$DOTFILES_REPO" >"$DOTYARD_CONFIG_FILE"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  local command_name
  for command_name in backup restore; do
    run --separate-stderr dotyard "$command_name" "$BACKUP"
    assert_exit_code 0
    assert_same_text 1 "$(grep -c "dotyard.conf has a mistake.*dotyard doctor" <<<"$stderr")"
  done
}

@test "with DOTYARD_REPO set, a mistake in the repo line only gives a warning" {
  printf '[[settings]]\nrepo ~/mydots\n' >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 0
  assert_contains "$stderr" "dotyard.conf has a mistake"
}

@test "a dry run of backup changes nothing and never calls sudo" {
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  cat >>"$BACKUP_LIST" <<'EOF'
[[system]]
path = /etc/passwd
command.dump.sql = touch "$HOME/command-was-run"
EOF
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard backup "$BACKUP" --dry-run
  assert_exit_code 0
  assert_contains "$output" "$FAKE_HOME/.ssh"
  assert_contains "$output" "/etc/passwd"
  assert_contains "$output" "system/dump.sql"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_nothing_at "$BACKUP"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo"
}

@test "a dry run of restore changes nothing" {
  dotyard backup "$BACKUP"
  remove_ssh_folder
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard restore "$BACKUP" --dry-run
  assert_exit_code 0
  assert_contains "$output" "restore $FAKE_HOME/.ssh/keys/my key"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a newer file is kept, an older one is replaced" {
  dotyard backup "$BACKUP"
  echo "newer" >"$FAKE_HOME/.ssh/script"
  touch -t 209901010000 "$FAKE_HOME/.ssh/script"
  chmod 700 "$FAKE_HOME/.ssh/keys"
  echo "older" >"$FAKE_HOME/.ssh/keys/my key"
  touch -t 200001010000 "$FAKE_HOME/.ssh/keys/my key"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$stderr" "$FAKE_HOME/.ssh/script: the file here is newer"
  assert_file_text "$FAKE_HOME/.ssh/script" "newer"
  assert_file_text "$FAKE_HOME/.ssh/keys/my key" "secret key"
}

@test "a damaged, extra or missing file stops restore" {
  dotyard backup "$BACKUP"
  remove_ssh_folder
  local copied_script="$BACKUP/files$FAKE_HOME/.ssh/script"

  echo "damaged" >>"$copied_script"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" ".ssh/script"
  assert_nothing_at "$FAKE_HOME/.ssh"

  echo "run me" >"$copied_script"
  echo "extra" >"$BACKUP/files$FAKE_HOME/.ssh/extra"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" ".ssh/extra"

  rm "$BACKUP/files$FAKE_HOME/.ssh/extra" "$copied_script"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_nothing_at "$FAKE_HOME/.ssh"
}

@test "a backup that never finished is refused" {
  dotyard backup "$BACKUP"
  rm "$BACKUP/SHA256SUMS"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "isn't a finished dotyard backup"
}

@test "a tampered path with .. is refused, also with right checksums" {
  dotyard backup "$BACKUP"
  remove_ssh_folder
  printf 'file\t644\t%s:x\t%s\n' "$(id -un)" "$FAKE_HOME/.ssh/../../escaped" >>"$BACKUP/file-list.tsv"
  write_new_checksums
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "this backup was changed"
  assert_nothing_at "$FAKE_HOME/.ssh"
  assert_nothing_at "$FAKE_MACHINE/escaped"
}

@test "a folder in the backup that became a link is refused" {
  dotyard backup "$BACKUP"
  remove_ssh_folder
  mkdir "$FAKE_MACHINE/elsewhere"
  mv "$BACKUP/files$FAKE_HOME/.ssh/script" "$FAKE_MACHINE/elsewhere/script"
  chmod -R u+w "$BACKUP/files$FAKE_HOME/.ssh"
  rm -r "$BACKUP/files$FAKE_HOME/.ssh"
  ln -s "$FAKE_MACHINE/elsewhere" "$BACKUP/files$FAKE_HOME/.ssh"
  write_new_checksums
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "this backup was changed"
  assert_nothing_at "$FAKE_HOME/.ssh"
}

@test "restore doesn't write through a link on this machine" {
  dotyard backup "$BACKUP"
  remove_ssh_folder
  mkdir "$FAKE_MACHINE/elsewhere"
  ln -s "$FAKE_MACHINE/elsewhere" "$FAKE_HOME/.ssh"
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$stderr" "a folder above it is a link now"
  assert_nothing_at "$FAKE_MACHINE/elsewhere/script"
}

@test "an ignored file in the dotfiles repo comes back, a present one is kept" {
  echo "private" >"$DOTFILES_REPO/config/git/private"
  ln -s "$DOTFILES_REPO/config/git" "$FAKE_HOME/.config/git"
  cat >"$BACKUP_LIST" <<'EOF'
[[git]]
path = $HOME/.config/git/private
path = $HOME/.config/git/ignore
EOF
  dotyard backup "$BACKUP"
  rm "$DOTFILES_REPO/config/git/private"
  echo "changed" >"$DOTFILES_REPO/config/git/ignore"
  touch -t 200001010000 "$DOTFILES_REPO/config/git/ignore"
  # The repo is outside the home folder, so this needs a yes.
  skip_without_terminal_support
  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 0
  assert_file_text "$DOTFILES_REPO/config/git/private" "private"
  assert_file_text "$DOTFILES_REPO/config/git/ignore" "changed"
}

@test "no answer means no files outside the home folder" {
  mkdir "$FAKE_MACHINE/other"
  echo "outside" >"$FAKE_MACHINE/other/file"
  cat >>"$BACKUP_LIST" <<EOF
[[other]]
path = $FAKE_MACHINE/other
EOF
  dotyard backup "$BACKUP"
  rm -r "$FAKE_MACHINE/other"
  remove_ssh_folder
  run --separate-stderr dotyard restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$stderr" "you didn't say yes to system files"
  assert_nothing_at "$FAKE_MACHINE/other"
  assert_file_text "$FAKE_HOME/.ssh/keys/my key" "secret key"
}

@test "restore asks for no password when sudo needs none" {
  skip_without_terminal_support
  mkdir "$FAKE_MACHINE/other"
  echo "outside" >"$FAKE_MACHINE/other/file"
  printf '[[other]]\npath = %s\n' "$FAKE_MACHINE/other" >>"$BACKUP_LIST"
  dotyard backup "$BACKUP"
  rm -r "$FAKE_MACHINE/other"
  touch "$FAKE_MACHINE/sudo-needs-no-password"
  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/other/file" "outside"
  assert_not_contains "$output" "password"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo -v"
}

@test "the output of commands is saved, also with a = in the command" {
  cat >>"$BACKUP_LIST" <<'EOF'
[[database]]
command.dump.sql = echo "my dump"
command.two-lines.txt = first = 1 2>/dev/null; printf 'one = 1\ntwo\n'
EOF
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 0
  assert_file_text "$BACKUP/commands/database/dump.sql" "my dump"
  assert_file_text "$BACKUP/commands/database/two-lines.txt" "$(printf 'one = 1\ntwo')"
  assert_contains "$(cat "$BACKUP/RESTORE.md")" "commands/database/dump.sql"
  # The output can hold passwords, so it isn't logged.
  assert_not_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "my dump"
}

@test "a command that fails makes the backup incomplete, but the rest is there" {
  cat >>"$BACKUP_LIST" <<'EOF'
[[database]]
command.dump.sql = echo half; false | cat
EOF
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "NOT complete"
  assert_nothing_at "$BACKUP/commands/database/dump.sql"
  assert_contains "$(cat "$BACKUP/RESTORE.md")" "Not in this backup"
  remove_ssh_folder
  dotyard restore "$BACKUP"
  assert_file_text "$FAKE_HOME/.ssh/keys/my key" "secret key"
}

@test "an entry for other machines is left out" {
  cat >>"$BACKUP_LIST" <<EOF
[[here]]
machines = some-other-one $(uname -n | cut -d. -f1)
path = ~/.config
[[elsewhere]]
path = ~/.local
machines = not-$(uname -n | cut -d. -f1)
EOF
  run --separate-stderr dotyard backup "$BACKUP" --dry-run
  assert_exit_code 0
  assert_contains "$output" "$FAKE_HOME/.config"
  assert_not_contains "$output" "$FAKE_HOME/.local"
}

@test "a comma between machines is a mistake, and nothing is backed up" {
  cat >>"$BACKUP_LIST" <<'EOF'
[[here]]
path = ~/.config
machines = laptop, server
EOF
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "backup.conf:5: machines has a comma in it; put spaces between the names"
  assert_nothing_at "$BACKUP"
}

@test "a path that isn't there gives a warning" {
  cat >>"$BACKUP_LIST" <<'EOF'
[[gone]]
path = ~/.gone
EOF
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 0
  assert_contains "$stderr" "$FAKE_HOME/.gone (gone): it isn't on this machine"
}

@test "a drive that doesn't keep permissions is refused" {
  # On FAT, chmod says it worked but changes nothing.
  printf '#!/bin/sh\nexit 0\n' >"$FAKE_MACHINE/commands/chmod"
  chmod 755 "$FAKE_MACHINE/commands/chmod"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "FAT"
  assert_nothing_at "$BACKUP"
}

@test "a drive that doesn't keep links is refused" {
  printf '#!/bin/sh\necho "Operation not permitted" >&2\nexit 1\n' >"$FAKE_MACHINE/commands/ln"
  chmod 755 "$FAKE_MACHINE/commands/ln"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "FAT"
  assert_nothing_at "$BACKUP"
}

@test "a folder in the dotfiles repo, or behind a link to it, is refused" {
  local refused_folder
  ln -s "$DOTFILES_REPO" "$FAKE_HOME/link-to-repo"
  for refused_folder in "$DOTFILES_REPO/backup" "$FAKE_HOME/link-to-repo/new/backup"; do
    run --separate-stderr dotyard backup "$refused_folder"
    assert_exit_code 1
    assert_contains "$stderr" "inside your dotfiles repo"
  done
  assert_nothing_at "$DOTFILES_REPO/backup"
  assert_nothing_at "$DOTFILES_REPO/new"
}

@test "a folder with something in it is refused" {
  mkdir "$BACKUP"
  echo "mine" >"$BACKUP/file"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "isn't empty"
  assert_file_text "$BACKUP/file" "mine"
}

@test "a folder inside one of the paths to copy is refused" {
  run --separate-stderr dotyard backup "$FAKE_HOME/.ssh/backup"
  assert_exit_code 1
  assert_nothing_at "$FAKE_HOME/.ssh/backup"
}

@test "a name with a line break is refused before anything is copied" {
  touch "$FAKE_HOME/.ssh/two"$'\n'"lines"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "line break"
  assert_nothing_at "$BACKUP"
}

@test "wrong paths and names in backup.conf are refused" {
  local wrong_entry
  for wrong_entry in "path = relative/path" "path = ~/a/../../b" "~/.ssh" \
    "command.../dump = echo hi" "machine = laptop" "[[../wrong]]" "[[wrong]]"; do
    printf '[[wrong]]\npath = ~/.ssh\n%s\n' "$wrong_entry" >"$BACKUP_LIST"
    run --separate-stderr dotyard backup "$BACKUP"
    assert_exit_code 1
    assert_contains "$stderr" "backup.conf"
    assert_nothing_at "$BACKUP"
  done
}

@test "no backup.conf, or no folder named" {
  run --separate-stderr dotyard backup
  assert_exit_code 2
  run --separate-stderr dotyard restore
  assert_exit_code 2
  rm "$BACKUP_LIST"
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 1
  assert_contains "$stderr" "config/dotyard/backup.conf"
}
