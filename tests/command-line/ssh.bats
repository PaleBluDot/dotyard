#!/usr/bin/env bats
#
# dotyard ssh: a key for this computer, making it known, and who may sign in.
# ssh-keygen, ssh-add and ssh-agent are the real ones, with keys made for each test. The
# op, gh, ip, tailscale and uname commands are pretend ones.

load ../fake-machine

setup() {
  create_fake_machine
  skip_on_macos
  SSH_FOLDER="$FAKE_HOME/.ssh"
  ALLOWED_FILE="$SSH_FOLDER/authorized_keys"
  SSH_CONFIG="$DOTFILES_REPO/config/ssh/config"
  RUN_LOG="$FAKE_HOME/.local/state/dotyard/dotyard.log"
  create_command uname 'if [ "$1" = -n ]; then echo laptop.example.com; else exec /usr/bin/env -i /bin/uname "$@"; fi'
  create_command ip 'echo "1.1.1.1 via 192.0.2.1 dev eth0 src 192.0.2.10 uid 1000"'
  # The agent listens in a folder with a short path: a long one isn't allowed.
  AGENT_FOLDER="$(mktemp -d /tmp/agent.XXXXXX)"
  # 3>&-: bats waits until everything that has its file 3 is gone.
  eval "$(ssh-agent -s -a "$AGENT_FOLDER/socket" 3>&-)" >/dev/null
  EXTRA_ENVIRONMENT+=("SSH_AUTH_SOCK=$AGENT_FOLDER/socket")
}

teardown() {
  if [[ -n ${AGENT_FOLDER:-} ]]; then
    kill "$SSH_AGENT_PID"
    rm -rf "$AGENT_FOLDER"
  fi
}

# Makes a pretend command. Argument 1: its name. Argument 2: what it does, in sh.
create_command() {
  printf '#!/bin/sh\n%s\n' "$2" >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Makes a key in ~/.ssh. Argument 1: the file name. Argument 2: the passphrase.
create_home_key() {
  mkdir -p -m 700 "$SSH_FOLDER"
  ssh-keygen -q -t ed25519 -N "${2:-}" -C "tester@$1" -f "$SSH_FOLDER/$1"
}

# Makes a key outside the home folder. Argument 1: whose it is.
# Sets: OTHER_KEY, the full path of its private key, and OTHER_LINE, its public key.
create_other_key() {
  mkdir -p "$FAKE_MACHINE/other-keys"
  OTHER_KEY="$FAKE_MACHINE/other-keys/$1"
  ssh-keygen -q -t ed25519 -N "" -C "$1" -f "$OTHER_KEY"
  OTHER_LINE="$(cat "$OTHER_KEY.pub")"
}

# Runs dotyard on a terminal. Types the first answer, and presses Enter ten times once a
# text is in the log: ssh-keygen forgets what was typed before it asks.
# Argument 1: the answer. Argument 2: the text. Argument 3: what to type before each
# Enter. The rest: the arguments for dotyard.
dotyard_with_passphrase() {
  local typed_answer="$1" text_before_passphrase="$2" passphrase="$3"
  shift 3
  {
    printf '%s\n' "$typed_answer"
    for _ in {1..100}; do
      if grep -qF "$text_before_passphrase" "$RUN_LOG" 2>/dev/null; then
        break
      fi
      sleep 0.2
    done
    for _ in {1..10}; do
      sleep 0.5
      printf '%s\n' "$passphrase"
    done
  } | run_dotyard_on_terminal "$@"
}

# Prints the keys that the agent has.
print_loaded_keys() {
  SSH_AUTH_SOCK="$AGENT_FOLDER/socket" ssh-add -L
}

# Checks that a command changed nothing in the home folder and the repo.
# Argument 1: what describe_home_and_repo printed before.
assert_nothing_changed() {
  assert_same_text "$1" "$(describe_home_and_repo)"
}

# Makes dotyard use the pretend 1Password, with two vaults and the keys of this computer
# and of a phone. Argument 1: none to leave out this computer's key.
use_password_manager() {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  printf '[[settings]]\npassword_manager = 1password\nssh_key_vault = My Keys\nssh_server_vault = Servers\n' >"$DOTYARD_CONFIG_FILE"
  create_other_key phone
  PHONE_LINE="$OTHER_LINE"
  create_other_key laptop
  LAPTOP_LINE="$OTHER_LINE"
  mkdir -p "$FAKE_MACHINE/op-values/v1/i1" "$FAKE_MACHINE/op-values/v1/i2" "$FAKE_MACHINE/op-values/My Keys/laptop"
  cut -d' ' -f1,2 "$FAKE_MACHINE/other-keys/laptop.pub" | tr -d '\n' >"$FAKE_MACHINE/op-values/v1/i1/public key"
  cut -d' ' -f1,2 "$FAKE_MACHINE/other-keys/phone.pub" | tr -d '\n' >"$FAKE_MACHINE/op-values/v1/i2/public key"
  cp "$OTHER_KEY" "$FAKE_MACHINE/op-values/My Keys/laptop/private key?ssh-format=openssh"
  echo "[]" >"$FAKE_MACHINE/op-all-items.json"
  print_op_keys laptop:i1 phone:i2 >"$FAKE_MACHINE/op-items.json"
  if [[ ${1:-} == none ]]; then
    mv "$FAKE_MACHINE/op-items.json" "$FAKE_MACHINE/op-items-with-new-key.json"
    print_op_keys phone:i2 >"$FAKE_MACHINE/op-items.json"
  fi
}

# Prints a list of keys as op does. Arguments: name:id for each key.
print_op_keys() {
  local key separator=""
  echo "["
  for key in "$@"; do
    printf '%s  {\n    "id": "%s",\n    "title": "%s",\n    "vault": {\n      "id": "v1"\n    }\n  }' \
      "$separator" "${key#*:}" "${key%:*}"
    separator=$',\n'
  done
  printf '\n]\n'
}

# ─── dotyard ssh keys ───────────────────────────────────────────────────

@test "keys: makes a key after a yes, loads it, and does nothing the second time" {
  run dotyard_with_passphrase y "Make a key for this computer? -> y" "" ssh keys
  assert_exit_code 0
  assert_contains "$(head -n 1 "$SSH_FOLDER/id_ed25519")" "OPENSSH PRIVATE KEY"
  assert_same_text "-rw-------" "$(ls -l "$SSH_FOLDER/id_ed25519" | cut -c1-10)"
  assert_same_text "drwx------" "$(ls -ld "$SSH_FOLDER" | cut -c1-10)"
  assert_same_text "$(cut -d' ' -f2 "$SSH_FOLDER/id_ed25519.pub")" "$(print_loaded_keys | cut -d' ' -f2)"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "the ssh-agent has it: ~/.ssh/id_ed25519"
  assert_nothing_changed "$files_before"
}

@test "keys: uses the key that is there, also one with a name of the user's own" {
  create_home_key work
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_contains "$(print_loaded_keys)" "$(cut -d' ' -f1,2 "$SSH_FOLDER/work.pub")"
  # A key that ssh uses by itself comes first.
  create_home_key id_ed25519
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_contains "$output" "loaded ~/.ssh/id_ed25519"
}

@test "keys: a passphrase needs a terminal, and is never in the output or the log" {
  create_home_key id_ed25519 "very secret"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_contains "$stderr" "run dotyard ssh keys on a terminal"
  rm "$RUN_LOG"
  run dotyard_with_passphrase "" "run start" "very secret" ssh keys
  assert_exit_code 0
  assert_contains "$(print_loaded_keys)" "$(cut -d' ' -f1,2 "$SSH_FOLDER/id_ed25519.pub")"
  assert_not_contains "$(cat "$RUN_LOG" "$JOURNAL")" "very secret"
}

@test "keys: writes a public key that is missing" {
  create_home_key id_ed25519
  local public_key
  public_key="$(cut -d' ' -f1,2 "$SSH_FOLDER/id_ed25519.pub")"
  rm "$SSH_FOLDER/id_ed25519.pub"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_contains "$(cat "$SSH_FOLDER/id_ed25519.pub")" "$public_key"
}

@test "keys: never writes over a file that is there" {
  mkdir -m 700 "$SSH_FOLDER"
  echo "something else" >"$SSH_FOLDER/id_ed25519.pub"
  run dotyard_with_answer y ssh keys
  assert_exit_code 1
  assert_contains "$output" "is there already"
  assert_file_text "$SSH_FOLDER/id_ed25519.pub" "something else"
  assert_nothing_at "$SSH_FOLDER/id_ed25519"
}

@test "keys: without a key, a terminal or an agent, says what to do" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard ssh keys --dry-run
  assert_exit_code 0
  assert_contains "$output" "would ask to make a new key"
  assert_nothing_changed "$files_before"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_contains "$stderr" "run dotyard ssh keys on a terminal to make one"
  create_home_key id_ed25519
  EXTRA_ENVIRONMENT=("SSH_AUTH_SOCK=$FAKE_MACHINE/no-agent")
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_contains "$stderr" "no ssh-agent is on"
}

@test "keys: refuses a ~/.ssh that is a part of the dotfiles repo" {
  mkdir "$DOTFILES_REPO/config/ssh"
  ln -s "$DOTFILES_REPO/config/ssh" "$SSH_FOLDER"
  run dotyard_with_answer y ssh keys
  assert_exit_code 1
  assert_contains "$output" "could end up in git"
  assert_same_text "" "$(ls -A "$DOTFILES_REPO/config/ssh")"
}

@test "keys: from the password manager into the agent, and never on the disk" {
  use_password_manager
  run --separate-stderr dotyard ssh keys --verbose
  assert_exit_code 0
  assert_contains "$(print_loaded_keys)" "$(cut -d' ' -f1,2 <<<"$LAPTOP_LINE")"
  assert_contains "$LAPTOP_LINE" "$(cat "$SSH_FOLDER/laptop.pub")"
  assert_same_text "laptop.pub" "$(ls -A "$SSH_FOLDER")"
  local part_of_key
  part_of_key="$(sed -n 3p "$OTHER_KEY")"
  assert_not_contains "$output$stderr$(cat "$RUN_LOG" "$JOURNAL" "$FAKE_MACHINE/op-calls")" "$part_of_key"
  if grep -rqF "$part_of_key" "$FAKE_HOME"; then
    fail_test "the private key is in a file"
  fi
  # The second time the manager isn't needed.
  rm "$FAKE_MACHINE/op-calls"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/op-calls"
}

@test "keys: makes the key in the password manager after a yes" {
  use_password_manager none
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "item create"
  run dotyard_with_answer y ssh keys
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_MACHINE/op-calls")" "item create --category SSH Key --vault My Keys --title laptop"
  assert_contains "$(print_loaded_keys)" "$(cut -d' ' -f1,2 <<<"$LAPTOP_LINE")"
}

@test "keys: loads the key that git signs with too" {
  use_password_manager
  # Not in the project: in a worktree of it, git can't find its repo from a container.
  cd "$FAKE_HOME"
  mkdir -p "$FAKE_MACHINE/op-values/My Keys/phone"
  cp "$FAKE_MACHINE/other-keys/phone" "$FAKE_MACHINE/op-values/My Keys/phone/private key?ssh-format=openssh"
  printf '[user]\n  signingkey = "key::%s"\n' "$PHONE_LINE" >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  assert_same_text 2 "$(print_loaded_keys | grep -c .)"
}

@test "keys: names the setting for the vault, and a dry run asks the manager nothing" {
  use_password_manager
  run --separate-stderr dotyard ssh keys --dry-run
  assert_exit_code 0
  assert_contains "$output" "would look for the key laptop"
  assert_nothing_at "$SSH_FOLDER"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
  sed -i '/ssh_key_vault/d' "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_contains "$stderr" "dotyard config set ssh_key_vault"
}

@test "keys: another key with this computer's name isn't replaced" {
  use_password_manager
  mkdir -m 700 "$SSH_FOLDER"
  echo "$PHONE_LINE" >"$SSH_FOLDER/laptop.pub"
  run --separate-stderr dotyard ssh keys
  assert_exit_code 1
  assert_file_text "$SSH_FOLDER/laptop.pub" "$PHONE_LINE"
}

# ─── dotyard ssh register ───────────────────────────────────────────────

# Makes an SSH config in the repo, without a line break at its end.
create_ssh_config() {
  mkdir -p "$(dirname "$SSH_CONFIG")"
  printf 'Host other laptop2 *.example.com\n    User me' >"$SSH_CONFIG"
  git -C "$DOTFILES_REPO" add .
  commit_in_repo "$DOTFILES_REPO" "feat: add an SSH config"
}

@test "register: adds the block after a yes, only once, and commits nothing" {
  create_ssh_config
  run dotyard_with_answer y ssh register --user tester
  assert_exit_code 0
  assert_contains "$output" "Everybody who can read your dotfiles repo sees this address"
  local expected_text=$'Host other laptop2 *.example.com\n    User me\n\nHost laptop\n    HostName 192.0.2.10\n    User tester'
  assert_file_text "$SSH_CONFIG" "$expected_text"
  assert_same_text " M config/ssh/config" "$(git -C "$DOTFILES_REPO" status --porcelain)"
  run --separate-stderr dotyard ssh register
  assert_exit_code 0
  assert_contains "$output" "registered already"
  assert_file_text "$SSH_CONFIG" "$expected_text"
}

@test "register: only Enter, no terminal and a dry run change nothing" {
  create_ssh_config
  run dotyard_with_answer "" ssh register
  assert_exit_code 1
  run --separate-stderr dotyard ssh register
  assert_exit_code 1
  assert_contains "$stderr" "on a terminal"
  run --separate-stderr dotyard ssh register --dry-run
  assert_exit_code 0
  assert_contains "$output" "Host laptop"
  assert_repo_unchanged
}

@test "register: the address of Tailscale, another port, and a new config file" {
  create_command tailscale 'echo 100.64.0.7'
  run dotyard_with_answer y ssh register --tailscale --port 2222 --user tester
  assert_exit_code 0
  assert_file_text "$SSH_CONFIG" $'Host laptop\n    HostName 100.64.0.7\n    User tester\n    Port 2222'
  assert_same_text "-rw-r--r--" "$(ls -l "$SSH_CONFIG" | cut -c1-10)"
}

@test "register: refuses values that could add something to the SSH config" {
  local wrong_value
  for wrong_value in $'192.0.2.1\n    ProxyCommand id' "192.0.2.1 x" "%h" "a;b"; do
    run --separate-stderr dotyard ssh register --ip "$wrong_value"
    assert_exit_code 2
    run --separate-stderr dotyard ssh register --user "$wrong_value"
    assert_exit_code 2
    run --separate-stderr dotyard ssh register --port "$wrong_value"
    assert_exit_code 2
  done
  run --separate-stderr dotyard ssh register --port 65536
  assert_exit_code 2
  run --separate-stderr dotyard ssh register --ip -oProxyCommand=id
  assert_exit_code 2
  assert_repo_unchanged
}

@test "register: doesn't write through a link, or take the place of the user's own config" {
  mkdir -p "$SSH_FOLDER"
  echo "Host mine" >"$SSH_FOLDER/config"
  run dotyard_with_answer y ssh register
  assert_exit_code 1
  assert_contains "$output" "copy it there first"
  assert_repo_unchanged
  mkdir "$DOTFILES_REPO/config/ssh"
  ln -s "$SSH_FOLDER/config" "$SSH_CONFIG"
  run dotyard_with_answer y ssh register
  assert_exit_code 1
  assert_file_text "$SSH_FOLDER/config" "Host mine"
}

@test "register: with a password manager the values are there, and ssh works on" {
  use_password_manager
  create_ssh_config
  mkdir -p "$SSH_FOLDER"
  ln -s "$SSH_CONFIG" "$SSH_FOLDER/config"
  run dotyard_with_answer y ssh register --user tester --port 2222
  assert_exit_code 0
  assert_contains "$(cat "$SSH_CONFIG")" "    HostName {{ secret://Servers/laptop/hostname }}"
  assert_contains "$(cat "$SSH_CONFIG")" "    Port {{ secret://Servers/laptop/port }}"
  assert_not_contains "$(cat "$SSH_CONFIG")" "192.0.2.10"
  assert_contains "$(cat "$SSH_FOLDER/config")" $'    HostName 192.0.2.10\n    User tester\n    Port 2222'
  # One question for everything.
  assert_same_text 1 "$(grep -c "\[Y/n\]" <<<"$output")"
}

@test "register: when the new config can't be filled in, the old one is back" {
  use_password_manager
  create_ssh_config
  mkdir -p "$SSH_FOLDER"
  ln -s "$SSH_CONFIG" "$SSH_FOLDER/config"
  # The item is there, but without its fields.
  print_op_keys laptop:i9 >"$FAKE_MACHINE/op-all-items.json"
  run dotyard_with_answer y ssh register
  assert_exit_code 1
  assert_repo_unchanged
  assert_linked_to_repo "$SSH_FOLDER/config" ssh/config
}

@test "register: GitHub gets the public key only after a yes" {
  create_home_key id_ed25519
  create_command gh "echo \"gh \$*\" >>'$COMMAND_LOG'"
  run dotyard_with_answer y ssh register
  assert_exit_code 0
  assert_contains "$output" "GitHub account, so that git can sign in there with it? [y/N]"
  assert_not_contains "$(cat "$COMMAND_LOG")" "ssh-key add"
  rm "$SSH_CONFIG"
  run dotyard_with_answer $'y\ny' ssh register
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh ssh-key add $SSH_FOLDER/id_ed25519.pub --title laptop --type authentication"
}

# ─── dotyard ssh allow ──────────────────────────────────────────────────

@test "allow: a line or a file, next to the user's own lines, only once" {
  mkdir -m 700 "$SSH_FOLDER"
  create_other_key own
  local own_text
  # With an option, spaces at the end, and no line break after the last line.
  own_text=$'# mine  \n\nfrom="192.0.2.1" '"$OTHER_LINE"
  printf '%s' "$own_text" >"$ALLOWED_FILE"
  chmod 644 "$ALLOWED_FILE"
  create_other_key phone
  run --separate-stderr dotyard ssh allow "$OTHER_LINE"
  assert_exit_code 0
  assert_contains "$output" "phone can sign in"
  create_other_key tablet
  run --separate-stderr dotyard ssh allow "$OTHER_KEY.pub"
  assert_exit_code 0
  assert_contains "$(cat "$ALLOWED_FILE")" "$own_text"$'\n# >>> dotyard'
  assert_same_text 3 "$(grep -c "^[^#]*ssh-ed25519" "$ALLOWED_FILE")"
  assert_same_text "-rw-------" "$(ls -l "$ALLOWED_FILE" | cut -c1-10)"
  assert_same_text "$own_text" "$(cat "$(ls -tr "$ALLOWED_FILE".bak-* | head -n 1)")"

  # Lines after dotyard's part stay too.
  echo "# after" >>"$ALLOWED_FILE"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard ssh allow "$OTHER_LINE" "$FAKE_MACHINE/other-keys/own.pub"
  assert_exit_code 0
  assert_contains "$output" "a line of your own"
  assert_nothing_changed "$files_before"
  create_other_key watch
  run --separate-stderr dotyard ssh allow --dry-run "$OTHER_LINE"
  assert_exit_code 0
  assert_contains "$output" "watch would be able to sign in"
  assert_nothing_changed "$files_before"
  run --separate-stderr dotyard ssh allow "$OTHER_LINE"
  assert_exit_code 0
  assert_same_text "# after" "$(tail -n 1 "$ALLOWED_FILE")"
}

@test "allow: refuses anything that isn't a public key, and doesn't show it" {
  create_other_key phone
  local wrong_key private_line
  private_line="$(sed -n 3p "$OTHER_KEY")"
  for wrong_key in "command=\"id\" $OTHER_LINE" "$OTHER_LINE"$'\n'"$OTHER_LINE" "ssh-ed25519 AAAAwrong x" \
    "$OTHER_KEY" "$private_line" "$(cat "$OTHER_KEY")"; do
    run --separate-stderr dotyard ssh allow "$wrong_key"
    if [[ $status -eq 0 ]]; then
      fail_test "expected an error"
    fi
    assert_not_contains "$output$stderr" "$private_line"
    assert_nothing_at "$ALLOWED_FILE"
  done
  assert_not_contains "$(cat "$RUN_LOG" "$JOURNAL")" "$private_line"
}

@test "allow: a list to choose from, which only comes back for a new key or --change" {
  create_home_key id_ed25519
  create_other_key phone
  cp "$OTHER_KEY.pub" "$SSH_FOLDER/phone.pub"
  run --separate-stderr dotyard ssh allow
  assert_exit_code 1
  assert_contains "$stderr" "needs a terminal"
  run dotyard_with_answer $'2\n' ssh allow
  assert_exit_code 0
  assert_contains "$output" "phone can sign in"
  assert_contains "$(cat "$ALLOWED_FILE")" "# not allowed: $(cat "$SSH_FOLDER/id_ed25519.pub")"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard ssh allow
  assert_exit_code 0
  assert_contains "$output" "may sign in to this computer: phone"
  assert_nothing_changed "$files_before"

  # The last key only goes after a yes. Enter means no.
  run dotyard_with_answer $'1\n\n' ssh allow --change
  assert_exit_code 1
  assert_contains "$output" "you lock yourself out"
  assert_nothing_changed "$files_before"
  run dotyard_with_answer $'1\n\ny' ssh allow --change
  assert_exit_code 0
  assert_same_text 0 "$(grep -c "^ssh-" "$ALLOWED_FILE" || true)"
}

@test "allow: chooses from the keys in the password manager" {
  use_password_manager
  run dotyard_with_answer $'2\n' ssh allow
  assert_exit_code 0
  assert_contains "$(cat "$ALLOWED_FILE")" $'\n'"$(cut -d' ' -f1,2 <<<"$PHONE_LINE") phone"
  assert_not_contains "$(cat "$FAKE_MACHINE/op-calls")" "private"
}

@test "allow: a file that dotyard doesn't understand stays as it is" {
  mkdir -m 700 "$SSH_FOLDER"
  create_other_key phone
  local start="# >>> dotyard ssh allow: dotyard writes this part >>>" end="# <<< dotyard ssh allow <<<" text
  for text in "$start" "$end" "$start"$'\n'"$start"$'\n'"$end" "$start"$'\nfrom="192.0.2.1" '"$OTHER_LINE"$'\n'"$end"; do
    echo "$text" >"$ALLOWED_FILE"
    run --separate-stderr dotyard ssh allow "$OTHER_LINE"
    assert_exit_code 1
    assert_file_text "$ALLOWED_FILE" "$text"
  done
  mv "$ALLOWED_FILE" "$FAKE_MACHINE/real-file"
  ln -s "$FAKE_MACHINE/real-file" "$ALLOWED_FILE"
  run --separate-stderr dotyard ssh allow "$OTHER_LINE"
  assert_exit_code 1
  assert_file_text "$FAKE_MACHINE/real-file" "$text"
}

@test "allow: a run that stops halfway leaves the old file" {
  mkdir -m 700 "$SSH_FOLDER"
  create_other_key own
  echo "$OTHER_LINE" >"$ALLOWED_FILE"
  create_other_key phone
  create_command mv 'exit 1'
  run --separate-stderr dotyard ssh allow "$OTHER_LINE"
  assert_exit_code 1
  assert_file_text "$ALLOWED_FILE" "$(cat "$FAKE_MACHINE/other-keys/own.pub")"
  assert_not_contains "$(ls -A "$SSH_FOLDER")" ".dotyard"
}

# ─── dotyard ssh ────────────────────────────────────────────────────────

@test "the overview shows how things are and the next step, and changes nothing" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard ssh
  assert_exit_code 0
  assert_contains "$output" "its key         none yet"
  assert_contains "$output" "Next: dotyard ssh keys"
  assert_nothing_changed "$files_before"
  create_home_key id_ed25519
  dotyard ssh keys
  run --separate-stderr dotyard ssh
  assert_contains "$output" "Next: dotyard ssh register"
  mkdir "$DOTFILES_REPO/config/ssh"
  echo 'host = "laptop"' >"$SSH_CONFIG"
  run --separate-stderr dotyard ssh
  assert_contains "$output" "Next: dotyard ssh allow"
  create_other_key phone
  dotyard ssh allow "$OTHER_LINE"
  # Also on a terminal: no question.
  run dotyard_with_answer "" ssh
  assert_exit_code 0
  assert_contains "$output" "may sign in     1 key(s)"
  assert_contains "$output" "Everything is set up."
}

@test "the overview offers the missing steps on a terminal" {
  create_home_key id_ed25519
  # Load the key, register, and switch on the only key.
  run dotyard_with_answer $'y\ny\ny\n1\n' ssh
  assert_exit_code 0
  assert_contains "$(cat "$SSH_CONFIG")" "Host laptop"
  assert_contains "$(cat "$ALLOWED_FILE")" $'\nssh-ed25519'
  run --separate-stderr dotyard ssh
  assert_contains "$output" "Everything is set up."
}

@test "keys and the overview work without a dotfiles repo" {
  rm -rf "$DOTFILES_REPO"
  create_home_key id_ed25519
  run --separate-stderr dotyard ssh keys
  assert_exit_code 0
  run --separate-stderr dotyard ssh
  assert_exit_code 0
  assert_contains "$output" "that needs a dotfiles repo"
  run --separate-stderr dotyard ssh register
  assert_exit_code 1
}

@test "wrong words and flags after ssh are refused" {
  local arguments
  for arguments in "ssh something" "ssh keys more" "ssh keys --ip 192.0.2.1" "ssh register --change" \
    "ssh register --ip" "ssh register --ip 192.0.2.1 --tailscale"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 2
  done
}
