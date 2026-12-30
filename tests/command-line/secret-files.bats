#!/usr/bin/env bats
#
# Configs with op:// references, which dotyard fills in from 1Password. The op
# command is a pretend one. ~/.config/git/ignore is the file with a secret.

load ../fake-machine

setup() {
  create_fake_machine
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  SECRET_FILE="$FAKE_HOME/.config/git/ignore"
  # As after a yes in an earlier run. password-manager.bats tests that question.
  mkdir -p "$FAKE_HOME/.local/state/dotyard"
  echo "op://vault/item/field -> ~/.config/git/ignore" >"$FAKE_HOME/.local/state/dotyard/used-secrets"
}

# Makes a file of the user's own where the filled-in file has to go.
create_own_file() {
  mkdir -p "$(dirname "$SECRET_FILE")"
  echo "my own" >"$SECRET_FILE"
}

@test "link fills in the file, and unlink removes it" {
  dotyard link git
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  local files_before
  files_before="$(describe_home_and_repo)"
  dotyard link git
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  dotyard unlink git
  assert_nothing_at "$SECRET_FILE"
}

@test "a real file, no terminal to ask on: leaves it alone" {
  create_own_file
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_file_text "$SECRET_FILE" "my own"
}

@test "a real file, answer yes: keeps it as .bak, and unlink puts it back" {
  skip_without_terminal_support
  create_own_file
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$SECRET_FILE.bak" "my own"
  dotyard unlink git
  assert_file_text "$SECRET_FILE" "my own"
}

@test "unlink leaves a real file alone" {
  create_own_file
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "left it alone"
  assert_file_text "$SECRET_FILE" "my own"
}

@test "a dry run with a real file in the way changes nothing" {
  create_own_file
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "would ask"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a backup that fails leaves the real file alone" {
  skip_without_terminal_support
  create_own_file
  # A pretend mv that can't make a backup.
  printf '#!/bin/sh\ncase "$*" in *.bak) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  run dotyard_with_answer y link git
  assert_exit_code 1
  assert_contains "$output" "couldn't back up"
  assert_file_text "$SECRET_FILE" "my own"
}

# Makes a link of the user's own where the filled-in file has to go.
create_own_link() {
  mkdir -p "$(dirname "$SECRET_FILE")"
  echo "my own" >"$FAKE_HOME/synced-file"
  ln -s "$FAKE_HOME/synced-file" "$SECRET_FILE"
}

@test "a link of your own, no terminal to ask on: leaves it alone" {
  create_own_link
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "a broken link of your own, no terminal to ask on: leaves it alone" {
  create_own_link
  rm "$FAKE_HOME/synced-file"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "a link of your own, answer yes: replaces only the link" {
  skip_without_terminal_support
  create_own_link
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_contains "$output" "Replace it?"
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$FAKE_HOME/synced-file" "my own"
}

@test "unlink leaves a link of your own alone" {
  create_own_link
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "left it alone"
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "an old link to the repo is replaced without asking" {
  mkdir -p "$(dirname "$SECRET_FILE")"
  ln -s "$DOTFILES_REPO/config/git/ignore" "$SECRET_FILE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$DOTFILES_REPO/config/git/ignore" "value: op://vault/item/field"
}

# Checks that link fails, that the user's file is still there, and that no file with
# a secret stays behind.
assert_link_keeps_own_file() {
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't write ~/.config/git/ignore"
  assert_file_text "$SECRET_FILE" "my own"
  assert_same_text "ignore" "$(ls -A "$(dirname "$SECRET_FILE")")"
}

@test "a filled-in file that can't be moved to its place leaves the old one" {
  create_own_file
  printf '#!/bin/sh\ncase "$*" in *.full*) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  assert_link_keeps_own_file
}

@test "a filled-in file that can't be written leaves the old one" {
  create_own_file
  # A pretend cat that stops halfway, as on a full disk.
  printf '#!/bin/sh\ncase "$*" in *.dotyard-inject*) echo half; exit 1 ;; esac\nexec /bin/cat "$@"\n' >"$FAKE_MACHINE/commands/cat"
  chmod 755 "$FAKE_MACHINE/commands/cat"
  assert_link_keeps_own_file
}

@test "Ctrl-C while 1Password fills in a file leaves nothing behind" {
  skip_without_terminal_support
  create_own_file
  rm "$FAKE_MACHINE/commands/op"
  # A pretend op that writes a secret and then presses Ctrl-C.
  printf '#!/bin/sh\n[ "$1" = inject ] || exit 0\necho pretend-secret >"$6"\nkill -INT 0\nsleep 5\n' >"$FAKE_MACHINE/commands/op"
  chmod 755 "$FAKE_MACHINE/commands/op"
  run dotyard_with_answer "" link --force git
  assert_exit_code 130
  assert_file_text "$SECRET_FILE" "my own"
  assert_same_text "ignore" "$(ls -A "$(dirname "$SECRET_FILE")")"
}

@test "nobody else can read a file with a secret while it is written" {
  # A pretend cat that notes the rights of the new file while it writes in it.
  printf '#!/bin/sh\ncase "$1" in *.dotyard-inject*) ls -l "$1.full" >"%s" ;; esac\nexec /bin/cat "$@"\n' \
    "$FAKE_MACHINE/rights-while-writing" >"$FAKE_MACHINE/commands/cat"
  chmod 755 "$FAKE_MACHINE/commands/cat"
  dotyard link git
  assert_same_text "-rw-------" "$(cut -c1-10 "$FAKE_MACHINE/rights-while-writing")"
  assert_same_text "-rw-------" "$(ls -l "$SECRET_FILE" | cut -c1-10)"
}

@test "a temporary file with a secret that can't be deleted is named" {
  printf '#!/bin/sh\ncase "$*" in *.dotyard-inject*) exit 1 ;; esac\nexec /bin/rm "$@"\n' >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't delete ~/.config/git/.dotyard-inject."
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
}
