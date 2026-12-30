#!/usr/bin/env bats
#
# scripts/check-manifests, on small manifests with mistakes in them.

load ../fake-machine

setup() {
  set_fake_machine_paths
  CHECKED_FOLDER="$FAKE_MACHINE/checked"
  mkdir -p "$CHECKED_FOLDER/manifests"
}

# Writes a manifest. Argument 1: its file name. The rest: its lines.
create_manifest() {
  local file_name="$1"
  shift
  printf '%s\n' "$@" >"$CHECKED_FOLDER/manifests/$file_name"
}

# Runs scripts/check-manifests on those manifests, with "run".
check_created_manifests() {
  run --separate-stderr "$TEST_BASH" "$PROJECT_FOLDER/scripts/check-manifests" "$CHECKED_FOLDER"
}

@test "check-manifests accepts a good manifest" {
  create_manifest fd.conf '[[package]]' 'apt = fd-find' '[[link]]' 'folder = ~/elsewhere'
  check_created_manifests
  assert_exit_code 0
  assert_same_text "1 manifests and 0 hooks are fine" "$output"
}

@test "check-manifests finds unknown sections, keys and managers" {
  # The wrong value on line 2 isn't reported: values are only checked in a
  # manifest that reads without mistakes.
  create_manifest fd.conf '[[tool]]' 'platforms = linux beos' 'colour = red' \
    '[[package]]' 'zypper = fd' '[[link.beos]]' '[[bat.package]]'
  check_created_manifests
  assert_exit_code 1
  assert_same_text 'manifests/fd.conf:3: unknown key colour in [[tool]]
manifests/fd.conf:5: unknown key zypper in [[package]]
manifests/fd.conf:6: unknown section [[link.beos]]
manifests/fd.conf:7: unknown section [[bat.package]]' "$output"
  assert_contains "$stderr" "4 problem(s)"
}

@test "check-manifests finds unknown platforms" {
  # The * must stay a *, and not become the names of files.
  create_manifest fd.conf '[[tool]]' 'platforms = linux beos *'
  check_created_manifests
  assert_exit_code 1
  assert_same_text 'manifests/fd.conf:2: unknown platform beos
manifests/fd.conf:2: unknown platform *' "$output"
}

@test "check-manifests doesn't call a manifest with a mistake a default one" {
  create_manifest fd.conf '[[pakage]]' 'apt = fd-find'
  # A folder can't be read as a file.
  mkdir "$CHECKED_FOLDER/manifests/folder.conf"
  check_created_manifests
  assert_exit_code 1
  assert_same_text "manifests/fd.conf:1: unknown section [[pakage]]
manifests/folder.conf: can't be read" "$output"
}

@test "check-manifests finds wrong values" {
  create_manifest fd.conf '[[tool]]' 'gui = yes' 'priority = low' 'command = find fd' \
    '[[package]]' 'yay = aur/fd' 'brew = - fd' '[[link]]' '. = ~/fd' 'a/../b = ~/fd' 'c = fd' \
    '[[clone]]' 'fd = ~/fd'
  check_created_manifests
  assert_exit_code 1
  local line_number
  for line_number in 2 3 4 6 7 9 10 11 13; do
    assert_contains "$output" "manifests/fd.conf:$line_number: "
  done
  assert_contains "$stderr" "9 problem(s)"
}

@test "check-manifests finds manifests that only repeat the defaults" {
  create_manifest empty.conf '# nothing'
  create_manifest linked.conf '[[link]]' 'folder = ~/.config/linked'
  create_manifest named.conf '[[tool]]' 'command = named'
  create_manifest old.yml 'version: 1'
  check_created_manifests
  assert_exit_code 1
  assert_contains "$output" "manifests/empty.conf: only repeats the defaults"
  assert_contains "$output" "manifests/linked.conf: link: this link is the default"
  assert_contains "$output" "manifests/named.conf:2: command: named is the default"
  assert_contains "$output" "manifests/old.yml: isn't named <tool>.conf"
}

@test "check-manifests: an empty link section means no links" {
  create_manifest aether.conf '[[link]]'
  check_created_manifests
  assert_exit_code 0
}

@test "check-manifests wants a platforms and a dry-run line in every hook" {
  mkdir "$CHECKED_FOLDER/hooks"
  printf '%s\n' '# platforms: linux mac' '# dry-run: yes' >"$CHECKED_FOLDER/hooks/good.sh"
  printf '%s\n' '# platforms: beos' '# dry-run: no' >"$CHECKED_FOLDER/hooks/wrong.sh"
  echo 'echo "--dry-run"' >"$CHECKED_FOLDER/hooks/without.sh"
  check_created_manifests
  assert_exit_code 1
  assert_same_text 'hooks/without.sh: has no "# platforms: ..." line in its first 30 lines
hooks/without.sh: has no "# dry-run: yes" line in its first 30 lines
hooks/wrong.sh: platforms: unknown platform beos
hooks/wrong.sh: has no "# dry-run: yes" line in its first 30 lines' "$output"
}
