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

# Makes a dotyard.conf with password_manager in it. Argument 1: the manager.
choose_password_manager() {
  printf '[[settings]]\npassword_manager = %s\n' "$1" >"$DOTYARD_CONFIG_FILE"
}

# Lets git's file have a secret, as after a yes in an earlier run.
# Argument 1: the reference.
allow_secret() {
  mkdir -p "$FAKE_HOME/.local/state/dotyard"
  echo "$1 -> ~/.config/git/ignore" >>"$FAKE_HOME/.local/state/dotyard/used-secrets"
}

# Makes a value for the pretend op, which git's file may have.
# Argument 1: vault/item/field. Argument 2: the value.
create_value() {
  allow_secret "secret://$1"
  allow_secret "op://$1"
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
  allow_secret "secret://vault/private-name/field"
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
  rm "$DOTYARD_CONFIG_FILE"
  assert_setting_is_named
}

@test "secret:// with none stops, and names the setting" {
  choose_password_manager none
  assert_setting_is_named
}

@test "secret:// with a manager that dotyard doesn't know stops, and doctor names the setting" {
  choose_password_manager something
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "run dotyard doctor to see what is wrong"
  run --separate-stderr dotyard doctor
  assert_contains "$output$stderr" "password_manager must be one of: none 1password"
  assert_nothing_at "$SECRET_FILE"
}

@test "op:// works without a manager" {
  rm "$DOTYARD_CONFIG_FILE"
  allow_secret "op://vault/item/field"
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

# ─── Which secrets the repo asks for ────────────────────────────────────

# Makes two config files with secrets that this machine didn't use before: one of git and
# one of starship.
create_files_with_new_secrets() {
  create_value vault/item/field "very-secret"
  rm "$FAKE_HOME/.local/state/dotyard/used-secrets"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  echo "a={{ op://vault/item/field }}" >"$DOTFILES_REPO/config/starship/starship.toml"
}

@test "new secrets are listed with their files, and asked about once for all tools" {
  skip_without_terminal_support
  create_files_with_new_secrets
  run dotyard_with_answer y link git starship
  assert_exit_code 0
  assert_contains "$output" "    secret://vault/item/field -> ~/.config/git/ignore"
  assert_contains "$output" "    op://vault/item/field -> ~/.config/starship.toml"
  assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  assert_contains "$(cat "$SECRET_FILE")" "very-secret"
  assert_same_text "-rw-------" "$(ls -l "$FAKE_HOME/.local/state/dotyard/used-secrets" | cut -c1-10)"

  # Nothing new, so nothing is shown.
  echo "changed {{ secret://vault/item/field }}" >"$SECRET_SOURCE"
  run dotyard_with_answer "" link git starship
  assert_exit_code 0
  assert_not_contains "$output" "secret://"
  assert_not_contains "$output" "[y/N]"
  assert_contains "$(cat "$SECRET_FILE")" "changed very-secret"

  # The same secret in another file is new.
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/starship/starship.toml"
  run dotyard_with_answer n link git starship
  assert_exit_code 1
  assert_contains "$output" "secret://vault/item/field -> ~/.config/starship.toml"
  assert_not_contains "$output" "-> ~/.config/git/ignore"
  assert_contains "$(cat "$FAKE_HOME/.config/starship.toml")" "a="
}

@test "no to new secrets: asks only once, gets nothing, and asks again next time" {
  skip_without_terminal_support
  create_files_with_new_secrets
  local attempt
  for attempt in 1 2; do
    run dotyard_with_answer "" link git starship
    assert_exit_code 1
    assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  done
  assert_nothing_at "$SECRET_FILE"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "new secrets without a terminal are left out, with a message" {
  create_files_with_new_secrets
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "secret://vault/item/field -> ~/.config/git/ignore"
  assert_contains "$stderr" "its new secrets weren't allowed"
  assert_nothing_at "$SECRET_FILE"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
  # Other people can read the journal.
  assert_not_contains "$(cat "$JOURNAL")" "vault/item"
}

@test "a dry run lists new secrets, and remembers nothing" {
  create_files_with_new_secrets
  run --separate-stderr dotyard link --dry-run git
  assert_exit_code 0
  assert_contains "$stderr" "secret://vault/item/field -> ~/.config/git/ignore"
  assert_contains "$output" "would ask: Get these secrets"
  assert_nothing_at "$FAKE_HOME/.local/state/dotyard/used-secrets"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "--force lists new secrets without a question" {
  create_files_with_new_secrets
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_contains "$stderr" "secret://vault/item/field -> ~/.config/git/ignore"
  assert_contains "$(cat "$SECRET_FILE")" "very-secret"
}

@test "a reference that asks for a private key or another form is refused, also with --force" {
  local reference
  # shellcheck disable=SC2016  # the $ is a part of the reference
  for reference in "{{ secret://vault/item/private key }}" "{{ op://vault/item/Private Key }}" \
    "{{ op://vault/item/section/private_key }}" "op://vault/item/private_key" \
    "{{ secret://vault/item/public key?ssh-format=openssh }}" '{{ op://vault/item/${NAME:-private key} }}'; do
    echo "$reference" >"$SECRET_SOURCE"
    run --separate-stderr dotyard link --force git
    assert_exit_code 1
    assert_contains "$stderr" "a reference to a secret"
    assert_nothing_at "$SECRET_FILE"
  done
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "a reference with control characters is refused, and isn't shown" {
  printf '{{ secret://vault/item/\033]0;title\007field }}\n' >"$SECRET_SOURCE"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "control characters"
  assert_not_contains "$output$stderr" "title"
  assert_not_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "title"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "a reference with an arrow or a character that changes the direction of text is refused" {
  local character
  for character in ' -> ' $'\xe2\x80\xae' $'\xe2\x81\xa6' $'\xe2\x80\x8f' $'\xd8\x9c'; do
    echo "{{ secret://vault/item/a${character}b }}" >"$SECRET_SOURCE"
    run --separate-stderr dotyard link --force git
    assert_exit_code 1
    assert_contains "$stderr" "a reference to a secret has a"
    assert_not_contains "$output$stderr" "vault/item"
    assert_nothing_at "$SECRET_FILE"
  done
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "op:// without {{ }} in a file that op may not fill in at once" {
  create_value vault/item/field "first-value"
  # The $ and the op:// that is a part of another word stay as they are.
  # shellcheck disable=SC2016
  printf 'home=$HOME a=op://vault/item/field, x-op://vault/item/field' >"$SECRET_SOURCE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  # shellcheck disable=SC2016
  assert_same_text 'home=$HOME a=first-value, x-op://vault/item/fieldx' "$(print_filled_content)"
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "inject"
}

# ─── Signing in to 1Password ────────────────────────────────────────────

# Makes op ask for a sign-in, and a hook of git that writes down its environment. There
# is a folder in memory, where a kept session would go.
prepare_sign_in() {
  touch "$FAKE_MACHINE/op-needs-sign-in"
  mkdir "$FAKE_MACHINE/memory" "$FAKE_HOME/.config/dotyard/hooks"
  EXTRA_ENVIRONMENT+=("XDG_RUNTIME_DIR=$FAKE_MACHINE/memory")
  echo "env >\"$FAKE_MACHINE/hook-environment\"" >"$FAKE_HOME/.config/dotyard/hooks/git.sh"
  chmod -R go-w "$FAKE_HOME/.config"
  create_value vault/item/field "very-secret"
  echo "{{ secret://vault/item/field }}" >"$SECRET_SOURCE"
}

@test "1Password: signs in once, leaves nothing behind, and hooks don't get the session" {
  skip_without_terminal_support
  prepare_sign_in
  echo "a={{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/starship/starship.toml"
  echo "secret://vault/item/field -> ~/.config/starship.toml" >>"$FAKE_HOME/.local/state/dotyard/used-secrets"
  run dotyard_with_answer "" link git starship
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "very-secret"
  assert_contains "$(cat "$FAKE_HOME/.config/starship.toml")" "very-secret"
  assert_same_text 1 "$(grep -c "^signin" "$FAKE_MACHINE/op-calls")"
  assert_same_text "" "$(ls -A "$FAKE_MACHINE/memory")"
  assert_contains "$(cat "$FAKE_MACHINE/hook-environment")" "DOTYARD_TOOL=git"
  assert_not_contains "$(cat "$FAKE_MACHINE/hook-environment")" "OP_SESSION"
}

@test "1Password: uses a session of the user's shell, and keeps it from the hooks" {
  prepare_sign_in
  EXTRA_ENVIRONMENT+=("OP_SESSION_test=pretend-session")
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "very-secret"
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "signin"
  assert_not_contains "$(cat "$FAKE_MACHINE/hook-environment")" "OP_SESSION"
}

@test "1Password: with keep_password_session the next run needs no password" {
  skip_without_terminal_support
  prepare_sign_in
  # The background process looks every second whether it can stop.
  EXTRA_ENVIRONMENT+=("OPSIGNIN_INTERVAL=1")
  # Right after the line with password_manager.
  echo "keep_password_session = true" >>"$DOTYARD_CONFIG_FILE"
  run dotyard_with_answer "" link git
  assert_exit_code 0
  assert_same_text "-rw-------" "$(ls -l "$FAKE_MACHINE/memory/dotyard-op-session" | cut -c1-10)"
  # Without a terminal, dotyard can't ask for the password.
  run --separate-stderr dotyard link --force git
  # The background process of the first run.
  kill "$(cat "$FAKE_MACHINE/memory/dotyard-op-session.keepalive")"
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "^signin" "$FAKE_MACHINE/op-calls")"
}

# Makes a session that dotyard kept, and one that the user saved with a script.
create_kept_sessions() {
  prepare_sign_in
  echo 'export OP_SESSION_test="pretend-session"' >"$FAKE_MACHINE/memory/dotyard-op-session"
  cp "$FAKE_MACHINE/memory/dotyard-op-session" "$FAKE_MACHINE/memory/op-session"
}

@test "1Password: without keep_password_session, dotyard ends its own session and no other" {
  create_kept_sessions
  run --separate-stderr dotyard link git
  # Without a terminal, dotyard can't ask for the password, and it uses neither session.
  assert_exit_code 1
  assert_same_text "op-session" "$(ls -A "$FAKE_MACHINE/memory")"
  assert_nothing_at "$SECRET_FILE"
}

@test "1Password: a command that needs no secrets also ends the session of dotyard, a dry run doesn't" {
  create_kept_sessions
  run --separate-stderr dotyard link --dry-run fd
  assert_exit_code 0
  assert_same_text $'dotyard-op-session\nop-session' "$(ls -A "$FAKE_MACHINE/memory")"
  run --separate-stderr dotyard status git
  assert_exit_code 0
  assert_same_text "op-session" "$(ls -A "$FAKE_MACHINE/memory")"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "1Password: the background process ends the session when the setting is gone" {
  create_kept_sessions
  EXTRA_ENVIRONMENT+=("OPSIGNIN_INTERVAL=1")
  echo "keep_password_session = true" >>"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  choose_password_manager 1password
  # At most 10 seconds.
  for _ in {1..50}; do
    if [[ ! -e $FAKE_MACHINE/memory/dotyard-op-session ]]; then
      break
    fi
    sleep 0.2
  done
  local files_left
  files_left="$(ls -A "$FAKE_MACHINE/memory")"
  # A process that is still there stops without this file. bats would wait for it.
  rm -f "$FAKE_MACHINE/memory/dotyard-op-session"
  assert_same_text $'dotyard-op-session.keepalive\nop-session' "$files_left"
}

# ─── SSH keys ───────────────────────────────────────────────────────────
# The functions are called directly here. ssh.bats tests dotyard ssh, which uses them.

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
  rm "$DOTYARD_CONFIG_FILE"
  run_dotyard_function list_ssh_keys Keys
  assert_exit_code 1
  assert_contains "$stderr" "password_manager"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}
