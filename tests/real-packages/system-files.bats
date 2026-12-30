#!/usr/bin/env bats
#
# Configs that dotyard copies to a place outside the home folder, through the
# distro's real sudo. Installs no packages, but changes files in /etc and
# /var/lib, so it only runs in a container that is thrown away afterwards.

load ../fake-machine

SYSTEM_FILE="/etc/dotyard-test/ignore"
SYSTEM_BACKUP="/var/lib/dotyard/backup$SYSTEM_FILE"

setup_file() {
  if [[ ! -f /etc/dotyard-test-container ]]; then
    echo "These tests change files in /etc. Run them with: tests/run" >&2
    return 1
  fi
}

# The git tool gets one system file. The machine already has another version of
# it, which belongs to a user that isn't root.
setup() {
  create_fake_machine
  rm "$FAKE_MACHINE/commands/sudo"
  "$TEST_TOOLS/yq/yq" eval -i ".tools.git.links = {\"git/ignore\": \"$SYSTEM_FILE\"}" \
    "$DOTFILES_REPO/config/dotfiles/manifest.yml"
  sudo mkdir -p "$(dirname "$SYSTEM_FILE")"
  echo "from before" | sudo tee "$SYSTEM_FILE" >/dev/null
  sudo chown daemon "$SYSTEM_FILE"
}

teardown() {
  sudo rm -rf "$(dirname "$SYSTEM_FILE")" /var/lib/dotyard
}

# No unlink here: that would remove the real git package.
@test "a system file is backed up with its owner" {
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_same_text "root" "$(stat -c %U "$SYSTEM_FILE")"
  assert_same_text "daemon" "$(sudo stat -c %U "$SYSTEM_BACKUP")"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
}

@test "a backup that fails leaves the system file alone, and no half backup" {
  # A pretend sudo whose cp stops halfway: cp -pP <file> <backup>.
  printf '#!/bin/sh\nif [ "$1" = cp ]; then\n  echo half | /usr/bin/sudo tee "$4" >/dev/null\n  exit 1\nfi\nexec /usr/bin/sudo "$@"\n' \
    >"$FAKE_MACHINE/commands/sudo"
  chmod 755 "$FAKE_MACHINE/commands/sudo"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't back up $SYSTEM_FILE"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
  assert_nothing_at "$SYSTEM_BACKUP"
}

@test "without a backup folder the system file is left alone" {
  # A file where the folder has to go, so mkdir fails.
  sudo rm -rf /var/lib/dotyard
  sudo touch /var/lib/dotyard
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't make the backup folder"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
}

@test "the dry run says when there would be no backup" {
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "the old one is kept in"
  sudo mkdir -p "$(dirname "$SYSTEM_BACKUP")"
  sudo touch "$SYSTEM_BACKUP"
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "without a backup"
}
