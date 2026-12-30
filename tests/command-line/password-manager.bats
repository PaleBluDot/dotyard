#!/usr/bin/env bats
#
# The password manager of the machine: configs with secret:// references, and SSH keys.
# The op command is a pretend one, and all secrets are made up. secret-files.bats has
# the tests of what happens to the user's own files. ~/.config/git/ignore is the file
# with a secret.

load ../fake-machine

setup() {
  create_fake_machine
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  SECRET_SOURCE="$DOTFILES_REPO/config/git/ignore"
  SECRET_FILE="$FAKE_HOME/.config/git/ignore"
  choose_password_manager 1password
}

# Sets password_manager. Not in dotyard.conf yet, because the list of settings there
# doesn't have it: dotyard keeps a setting in a variable with this name, with an = sign
# in front of the value.
# Argument 1: the manager.
choose_password_manager() {
  EXTRA_ENVIRONMENT=("SETTING_password_manager==$1")
}

# Makes a value for the pretend op. Argument 1: vault/item/field. Argument 2: the value.
create_value() {
  mkdir -p "$FAKE_MACHINE/op-values/$(dirname "$1")"
  printf '%s' "$2" >"$FAKE_MACHINE/op-values/$1"
}

# Prints the filled-in file without the five lines that dotyard puts above it. The x at
# the end keeps the line breaks before it.
print_filled_content() {
  tail -n +6 "$SECRET_FILE" && printf x
}

@test "secret:// and op:// in one file are both filled in" {
  create_value "vault/my item/field" "first-value"
  create_value "vault/other/part/field" "second-value"
  printf 'a={{ secret://vault/my item/field }}{{op://vault/other/part/field}}\n\nb={{ secret://vault/my item/field }}' >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text $'a=first-valuesecond-value\n\nb=first-valuex' "$(print_filled_content)"
  assert_same_text "-rw-------" "$(ls -l "$SECRET_FILE" | cut -c1-10)"
}

@test "a value with special characters goes in as it is" {
  local value=$'it\'s "a" $HOME $(id) \x60id\x60 \\n & %s {{ secret://vault/item/other }}\nsecond line\n'
  create_value vault/item/field "$value"
  echo "[{{ secret://vault/item/field }}]" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "[$value]"$'\nx' "$(print_filled_content)"
}

@test "a secret isn't in the output, the logs or the arguments of a program" {
  local program_name program_path
  create_value vault/item/field "very-secret"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  # Every program that dotyard could give the value to first writes down its arguments.
  for program_name in cat mv chmod rm mktemp tail head grep sed awk cut tr date ls mkdir dirname sha256sum; do
    program_path="$(command -v "$program_name")"
    printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' \
      "$FAKE_MACHINE/arguments" "$program_path" >"$FAKE_MACHINE/commands/$program_name"
    chmod 755 "$FAKE_MACHINE/commands/$program_name"
  done
  run --separate-stderr dotyard link --verbose git
  assert_exit_code 0
  # Once more with a value that changed, which compares the two files.
  create_value vault/item/field "very-secret-2"
  run --separate-stderr dotyard link --verbose --force git
  assert_exit_code 0
  assert_contains "$(/bin/cat "$SECRET_FILE")" "very-secret-2"
  assert_not_contains "$output$stderr" "very-secret"
  assert_contains "$(/bin/cat "$FAKE_MACHINE/arguments")" "dotyard-inject"
  assert_not_contains "$(/bin/cat "$FAKE_MACHINE/arguments" "$FAKE_MACHINE/op-calls" "$JOURNAL" \
    "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "very-secret"
}

@test "a missing secret leaves the old file, and no half-made one" {
  create_value vault/item/field "very-secret"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  dotyard link git
  local content_before
  content_before="$(cat "$SECRET_FILE")"
  echo "{{ secret://vault/item/field }} {{ secret://vault/private-name/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "private-name"
  assert_not_contains "$output$stderr" "very-secret"
  assert_not_contains "$(cat "$JOURNAL")" "private-name"
  assert_file_text "$SECRET_FILE" "$content_before"
  assert_same_text "ignore" "$(ls -A "$(dirname "$SECRET_FILE")")"
}

@test "a reference that isn't complete is a mistake" {
  local reference
  create_value vault/item/field "very-secret"
  for reference in "{{ secret://vault/item }}" "{{ secret://vault//field }}" "{{ secret://vault/item/field"; do
    echo "{{ secret://vault/item/field }} $reference" >"$SECRET_SOURCE"
    run --separate-stderr dotyard link git
    assert_exit_code 1
    assert_contains "$stderr" "a reference to a secret"
    assert_nothing_at "$SECRET_FILE"
  done
}

# Checks that link stops at the file with secret:// and names the setting, and that the
# file that is there stays.
assert_setting_is_named() {
  mkdir -p "$(dirname "$SECRET_FILE")"
  echo "my own" >"$SECRET_FILE"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "password_manager"
  assert_contains "$stderr" "dotyard.conf"
  assert_file_text "$SECRET_FILE" "my own"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "secret:// without a manager stops, and names the setting" {
  EXTRA_ENVIRONMENT=()
  assert_setting_is_named
}

@test "secret:// with none stops, and names the setting" {
  choose_password_manager none
  assert_setting_is_named
}

@test "secret:// with a manager that dotyard doesn't know stops, and names the setting" {
  choose_password_manager something
  assert_setting_is_named
}

@test "op:// works without a manager" {
  EXTRA_ENVIRONMENT=()
  echo "{{ op://vault/item/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "pretend-secret"
}

@test "without op, the file is left alone and op is named" {
  rm "$FAKE_MACHINE/commands/op"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "needs op, the command line program of 1password"
  assert_nothing_at "$SECRET_FILE"
}

@test "secret:// in only a comment makes a filled-in file, as op:// does" {
  local scheme
  for scheme in op secret; do
    echo "# see $scheme://" >"$SECRET_SOURCE"
    run --separate-stderr dotyard link git
    assert_exit_code 0
    if [[ -L $SECRET_FILE ]]; then
      fail_test "expected a filled-in file, not a link"
    fi
    assert_contains "$(cat "$SECRET_FILE")" "GENERATED FILE"
    dotyard unlink git
  done
}

@test "a dry run doesn't ask the manager for anything" {
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link --dry-run git
  assert_exit_code 0
  assert_contains "$output" "would fill"
  assert_nothing_at "$SECRET_FILE"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

# ─── SSH keys ───────────────────────────────────────────────────────────
# No command uses these functions yet, so they are called directly.

# Loads all of dotyard's files and runs one function, with "run".
# Arguments: the function and its arguments.
run_dotyard_function() {
  # shellcheck disable=SC2016  # the other Bash fills these in
  run --separate-stderr env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" DOTYARD_REPO="$DOTFILES_REPO" \
    TERM=dumb LANG=C ${EXTRA_ENVIRONMENT[@]+"${EXTRA_ENVIRONMENT[@]}"} \
    "$TEST_BASH" -c '
      set -euo pipefail
      SELF_FILE="$1/dotyard"
      source_folder="$1/src"
      shift
      while IFS= read -r module_path; do
        case "$module_path" in "" | "#"*) continue ;; esac
        source "$source_folder/$module_path"
      done <"$source_folder/modules.list"
      find_dotfiles_repo
      "$@"
    ' dotyard-function "$PROJECT_FOLDER" "$@" </dev/null
}

# Makes two SSH keys for the pretend op, in the form of the real one.
create_ssh_keys() {
  cat >"$FAKE_MACHINE/op-items.json" <<'JSON'
[
  {
    "id": "item1",
    "title": "laptop",
    "version": 1,
    "vault": {
      "id": "vault1",
      "name": "Keys"
    },
    "category": "SSH_KEY"
  },
  {
    "id": "item2",
    "title": "work \"a\" \\ b/c \u0026 d",
    "version": 1,
    "vault": {
      "id": "vault1",
      "name": "Keys"
    },
    "category": "SSH_KEY"
  }
]
JSON
  create_value "vault1/item1/public key" "ssh-ed25519 AAAAfirst"
  create_value "vault1/item2/public key" "ssh-ed25519 AAAAsecond"
}

@test "the SSH keys are listed with their public keys only" {
  create_ssh_keys
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 0
  assert_same_text $'laptop\tssh-ed25519 AAAAfirst\nwork "a" \\ b/c & d\tssh-ed25519 AAAAsecond' "$output"
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "private"
  run_dotyard_function print_ssh_public_key Keys laptop
  assert_same_text "ssh-ed25519 AAAAfirst" "$output"
  run_dotyard_function print_ssh_public_key Keys other
  assert_exit_code 1
}

@test "an empty list of SSH keys is fine, one that can't be read isn't" {
  echo "[]" >"$FAKE_MACHINE/op-items.json"
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 0
  assert_same_text "" "$output"
  echo '[{"id":"item1","title":"laptop"}]' >"$FAKE_MACHINE/op-items.json"
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 1
  create_ssh_keys
  rm "$FAKE_MACHINE/op-values/vault1/item2/public key"
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 1
}

@test "a new SSH key is made in the manager, and leaves no file" {
  create_ssh_keys
  local files_before
  files_before="$(describe_home_and_repo)"
  run_dotyard_function make_ssh_key Keys desktop
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_MACHINE/op-calls")" "item create --category SSH Key --vault Keys --title desktop"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "no second SSH key with the same name, and none when the list can't be read" {
  create_ssh_keys
  run_dotyard_function make_ssh_key Keys laptop
  assert_exit_code 1
  assert_contains "$stderr" "already an SSH key called laptop"
  rm "$FAKE_MACHINE/op-items.json"
  run_dotyard_function make_ssh_key Keys desktop
  assert_exit_code 1
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "item create"
}

@test "SSH keys without a manager: names the setting" {
  EXTRA_ENVIRONMENT=()
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 1
  assert_contains "$stderr" "password_manager"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}
