#!/usr/bin/env bats
#
# dotyard backup and restore with files of root and of a service's user, through
# the distro's real sudo. Installs no packages, but changes files in /etc, so it
# only runs in a container that is thrown away afterwards.

load ../fake-machine

SYSTEM_FOLDER="/etc/dotyard-test"

setup_file() {
  if [[ ! -f /etc/dotyard-test-container ]]; then
    echo "These tests change files in /etc. Run them with: tests/run" >&2
    return 1
  fi
}

setup() {
  create_fake_machine
  rm "$FAKE_MACHINE/commands/sudo"
  BACKUP="$FAKE_MACHINE/drive/server"
  mkdir -p "$FAKE_MACHINE/drive" "$DOTFILES_REPO/config/dotyard"
  # A folder only root can look in, a file only root can read, and a file of a
  # service's own user.
  sudo useradd --system test-service
  sudo mkdir -m 750 "$SYSTEM_FOLDER"
  echo "root only" | sudo tee "$SYSTEM_FOLDER/secret" >/dev/null
  sudo chmod 600 "$SYSTEM_FOLDER/secret"
  echo "of the service" | sudo tee "$SYSTEM_FOLDER/service" >/dev/null
  sudo chown test-service:test-service "$SYSTEM_FOLDER/service"
  sudo chmod 4750 "$SYSTEM_FOLDER/service"
  echo "my own" >"$FAKE_HOME/.my-own"
  cat >"$DOTFILES_REPO/config/dotyard/backup.yml" <<EOF
tools:
  service:
    paths:
      - $SYSTEM_FOLDER/secret
      - $SYSTEM_FOLDER/service
  mine:
    paths: [~/.my-own]
EOF
}

teardown() {
  sudo rm -rf "$SYSTEM_FOLDER" "$BACKUP"
  if id test-service >/dev/null 2>&1; then
    sudo userdel test-service
  fi
}

# Prints the permissions and owner of a file. Argument 1: the file.
permissions_and_owner() {
  sudo stat -c '%a %U:%G' "$1"
}

@test "files of root come back with their owner and permissions" {
  run --separate-stderr dotyard backup "$BACKUP"
  assert_exit_code 0
  assert_same_text "600 root:root" "$(permissions_and_owner "$BACKUP/files$SYSTEM_FOLDER/secret")"
  sudo rm -r "$SYSTEM_FOLDER"
  rm "$FAKE_HOME/.my-own"

  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$output" "$SYSTEM_FOLDER/secret"
  assert_same_text "750 root:root" "$(permissions_and_owner "$SYSTEM_FOLDER")"
  assert_same_text "600 root:root" "$(permissions_and_owner "$SYSTEM_FOLDER/secret")"
  assert_same_text "4750 test-service:test-service" "$(permissions_and_owner "$SYSTEM_FOLDER/service")"
  assert_same_text "root only" "$(sudo cat "$SYSTEM_FOLDER/secret")"
  assert_same_text "$(id -un)" "$(stat -c %U "$FAKE_HOME/.my-own")"
}

@test "owners go by name, also when the user has another number now" {
  dotyard backup "$BACKUP"
  sudo rm -r "$SYSTEM_FOLDER"
  sudo userdel test-service
  sudo useradd --system --uid 987 test-service
  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 0
  assert_same_text "4750 test-service:test-service" "$(permissions_and_owner "$SYSTEM_FOLDER/service")"
}

@test "a file whose owner is gone isn't restored, the rest is" {
  dotyard backup "$BACKUP"
  sudo rm -r "$SYSTEM_FOLDER"
  sudo userdel test-service
  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 1
  assert_contains "$output" "does its owner test-service"
  assert_same_text "secret" "$(sudo ls -A "$SYSTEM_FOLDER")"
}

@test "a no leaves system files alone and restores your own" {
  dotyard backup "$BACKUP"
  sudo rm -r "$SYSTEM_FOLDER"
  rm "$FAKE_HOME/.my-own"
  run dotyard_with_answer n restore "$BACKUP"
  assert_exit_code 0
  assert_nothing_at "$SYSTEM_FOLDER"
  assert_file_text "$FAKE_HOME/.my-own" "my own"
}

@test "a newer file of root is kept, also in a folder only root can look in" {
  dotyard backup "$BACKUP"
  echo "newer" | sudo tee "$SYSTEM_FOLDER/secret" >/dev/null
  sudo touch -d "2099-01-01" "$SYSTEM_FOLDER/secret"
  run dotyard_with_answer y restore "$BACKUP"
  assert_exit_code 0
  assert_contains "$output" "$SYSTEM_FOLDER/secret: the file here is newer"
  assert_same_text "newer" "$(sudo cat "$SYSTEM_FOLDER/secret")"
}

@test "a dry run never calls sudo" {
  dotyard backup "$BACKUP"
  ln -s "$TESTS_FOLDER/fake-commands/sudo" "$FAKE_MACHINE/commands/sudo"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  run --separate-stderr dotyard backup "$FAKE_MACHINE/drive/second" --dry-run
  assert_exit_code 0
  run --separate-stderr dotyard restore "$BACKUP" --dry-run
  assert_exit_code 0
  assert_contains "$output" "restore $SYSTEM_FOLDER/secret"
  assert_same_text "" "$(cat "$COMMAND_LOG")"
  assert_nothing_at "$FAKE_MACHINE/drive/second"
}
