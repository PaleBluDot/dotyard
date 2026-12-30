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

@test "checksums work with only shasum, as on macOS" {
  skip_on_macos
  # A folder with every program of this system except sha256sum.
  local programs_folder="$FAKE_MACHINE/programs-of-macos" program_path real_sha256sum
  real_sha256sum="$(command -v sha256sum)"
  mkdir "$programs_folder"
  for program_path in /usr/local/bin/* /usr/bin/* /bin/* /usr/sbin/* /sbin/*; do
    ln -sf "$program_path" "$programs_folder/"
  done
  rm "$programs_folder/sha256sum"
  rm -f "$programs_folder/shasum"
  # busybox chooses what to do by its own name, so call the real path.
  printf '#!/bin/sh\nexec "%s"\n' "$real_sha256sum" >"$programs_folder/shasum"
  chmod 755 "$programs_folder/shasum"
  FAKE_PATH="$FAKE_MACHINE/commands:$FAKE_MACHINE/installed-programs:$TEST_TOOLS/yq:$programs_folder"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "" "$stderr"
  # The checksum is right: the second run sees that nothing changed.
  run --separate-stderr dotyard link --verbose git
  assert_contains "$output" "source unchanged"
}
