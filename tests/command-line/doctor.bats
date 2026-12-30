#!/usr/bin/env bats
#
# dotyard doctor, which changes nothing, and dotyard doctor fix, which repairs what has
# only one right answer.

load ../fake-machine

setup() {
  create_fake_machine
  COMMAND_LINK="$FAKE_HOME/.local/bin/dotyard"
}

# Prints a line for everything in the home folder, the repo and dotyard's own folder, with
# permissions and a checksum. Only dotyard's log is left out: every run writes in it.
describe_everything() {
  local path permissions
  find "$FAKE_HOME" "$DOTFILES_REPO" "$FAKE_MACHINE/program" \
    ! -path "$FAKE_HOME/.local/state/dotyard/dotyard.log" | LC_ALL=C sort | while IFS= read -r path; do
    permissions="$(ls -ld "$path" | cut -c1-10)"
    if [[ -L $path ]]; then
      echo "$permissions $path -> $(readlink "$path")"
    elif [[ -f $path ]]; then
      echo "$permissions $path $(cksum <"$path")"
    else
      echo "$permissions $path"
    fi
  done
}

# Gives the machine a problem of every kind that doctor fix repairs, apart from git, and
# two that it leaves alone: fd is a folder of the user's own, and gitt is a typing mistake.
create_problems() {
  # link also makes the log folder, so that only the log itself changes after this.
  dotyard link git starship fd
  rm "$FAKE_HOME/.gitconfig" "$FAKE_HOME/.config/fd"
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  "$FAKE_MACHINE/commands/apt" -o none remove -y starship
  "$FAKE_MACHINE/commands/brew" uninstall starship
  chmod go+w "$FAKE_HOME/.config/dotyard"
  sed -e 's/^\[\[settings\]\]$/&\
theme = sea/' -e 's/^\[\[tools\]\]$/&\
gitt/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cat "$FAKE_MACHINE/new-config" >"$DOTYARD_CONFIG_FILE"
  : >"$COMMAND_LOG"
}

# Checks what create_problems made, after a repair.
assert_problems_are_repaired() {
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_same_text "$DOTYARD_PROGRAM" "$(readlink "$COMMAND_LINK")"
  assert_contains "$(cat "$COMMAND_LOG")" "starship"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "theme"
  assert_same_text "drwxr-xr-x" "$(ls -ld "$FAKE_HOME/.config/dotyard" | cut -c1-10)"
}

# Checks that what create_problems made of the user's own is still there.
assert_own_things_are_left_alone() {
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_nothing_at "$FAKE_HOME/.config/fd.bak"
  assert_contains "$(tools_in_config tools)" "gitt"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y gitt"
}

# ─── doctor changes nothing ─────────────────────────────────────────────

@test "doctor changes nothing, and names doctor fix" {
  local files_before arguments
  create_problems
  files_before="$(describe_everything)"
  for arguments in "doctor" "doctor --force" "doctor -v" "doctor git"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_same_text "$files_before" "$(describe_everything)"
    assert_contains "$stderr" "git: config/git/gitconfig -> ~/.gitconfig: not linked (dotyard doctor fix repairs this)"
    assert_not_contains "$(cat "$COMMAND_LOG")" "install -y"
  done
  assert_contains "$stderr" "doctor git: 1 problem; to repair 1 of 1, run: dotyard doctor fix git"
}

@test "doctor on a new machine writes no dotyard.conf" {
  local files_before
  dotyard status
  rm -f "$DOTYARD_CONFIG_FILE"
  files_before="$(describe_everything)"
  run --separate-stderr dotyard doctor
  assert_same_text "$files_before" "$(describe_everything)"
  assert_contains "$output" "dotyard.conf: not there yet"
}

@test "doctor finds no problems after link and doctor fix" {
  dotyard link git fd starship
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "doctor: all checks passed"
}

# ─── The question ───────────────────────────────────────────────────────

@test "doctor fix without a terminal or with --dry-run changes nothing" {
  local files_before
  create_problems
  files_before="$(describe_everything)"
  run --separate-stderr dotyard doctor fix
  assert_exit_code 1
  assert_contains "$stderr" "add --force"
  assert_same_text "$files_before" "$(describe_everything)"
  run --separate-stderr dotyard doctor fix --dry-run --force
  assert_exit_code 0
  assert_contains "$output" "  - git: link ~/.gitconfig to config/git/gitconfig"
  assert_same_text "$files_before" "$(describe_everything)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y"
}

@test "doctor fix with the answer no changes nothing" {
  local files_before
  skip_without_terminal_support
  create_problems
  files_before="$(describe_everything)"
  run dotyard_with_answer n doctor fix
  assert_exit_code 1
  assert_same_text "$files_before" "$(describe_everything)"
}

@test "doctor fix asks once and repairs everything" {
  skip_without_terminal_support
  create_problems
  run dotyard_with_answer y doctor fix
  assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  assert_problems_are_repaired
  assert_own_things_are_left_alone
  # The folder in the way is still a problem.
  assert_exit_code 1
  assert_contains "$output" "Repaired:"
  assert_contains "$output" "Left for you:"
  assert_contains "$output" "run: dotyard link fd"
}

@test "doctor fix --force repairs the same, and replaces nothing of the user" {
  create_problems
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_problems_are_repaired
  assert_own_things_are_left_alone
  assert_contains "$stderr" "doctor fix: 1 problem left"
}

# ─── What it repairs, and what it leaves ────────────────────────────────

@test "doctor fix follows a repo that moved" {
  dotyard link git fd
  dotyard doctor fix --force
  mv "$DOTFILES_REPO" "$FAKE_MACHINE/new-place"
  DOTFILES_REPO="$FAKE_MACHINE/new-place"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "doctor fix makes the dotyard command again after dotyard moved" {
  dotyard doctor fix --force
  mv "$FAKE_MACHINE/program" "$FAKE_MACHINE/new-program"
  DOTYARD_PROGRAM="$FAKE_MACHINE/new-program/dotyard"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  assert_same_text "$DOTYARD_PROGRAM" "$(readlink "$COMMAND_LINK")"
}

@test "doctor fix leaves links of the user alone" {
  local files_before
  dotyard link git fd
  dotyard doctor fix --force
  rm "$FAKE_HOME/.config/fd" "$FAKE_HOME/.gitconfig" "$COMMAND_LINK"
  # A link to something that is there, and one to something that isn't.
  ln -s "$FAKE_MACHINE/program" "$FAKE_HOME/.config/fd"
  ln -s /somewhere/else "$FAKE_HOME/.gitconfig"
  echo "my own" >"$COMMAND_LINK"
  files_before="$(describe_everything)"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$output" "nothing that dotyard doctor fix can repair"
  assert_same_text "$files_before" "$(describe_everything)"
  assert_contains "$stderr" "dotyard link fd"
  assert_contains "$stderr" "dotyard link git"
  assert_contains "$stderr" "~/.local/bin/dotyard isn't this dotyard"
}

@test "doctor fix leaves a mistake in dotyard.conf, and then repairs no tools" {
  local config_before
  dotyard link git fd
  dotyard doctor fix --force
  rm "$FAKE_HOME/.config/fd"
  printf '%s\n' "[[settings]]" "shel = zsh" "theme = sea" "[[tools]]" fd git >"$DOTYARD_CONFIG_FILE"
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" 'dotyard.conf:2: "shel = zsh": unknown key shel'
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"
  assert_nothing_at "$FAKE_HOME/.config/fd"
}

@test "doctor fix fills in a file with secrets again when its source is newer" {
  local secret_file="$FAKE_HOME/.config/git/ignore"
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  dotyard link git
  dotyard doctor fix --force
  echo "newer: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  chmod 644 "$secret_file"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "older than its source in the repo"
  assert_contains "$stderr" "others can open it"
  assert_contains "$(cat "$secret_file")" "value: "
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  assert_contains "$(cat "$secret_file")" "newer: pretend-secret"
  assert_same_text "-rw-------" "$(ls -l "$secret_file" | cut -c1-10)"
}

@test "doctor fix says that a repair failed" {
  dotyard link git fd
  dotyard doctor fix --force
  rm "$FAKE_HOME/.config/fd"
  # Nothing can be made in this folder.
  chmod a-w "$FAKE_HOME/.config"
  run --separate-stderr dotyard doctor fix --force
  chmod u+w "$FAKE_HOME/.config"
  assert_exit_code 1
  assert_not_contains "$output" "Repaired:"
  assert_contains "$stderr" "not repaired: fd: link ~/.config/fd to config/fd"
}

@test "doctor fix installs git" {
  local program_path
  skip_on_macos
  # Every program of this machine except git.
  mkdir "$FAKE_MACHINE/programs-without-git"
  for program_path in /bin/* /usr/bin/* /usr/local/bin/*; do
    if [[ ${program_path##*/} != git ]]; then
      ln -sf "$program_path" "$FAKE_MACHINE/programs-without-git/"
    fi
  done
  FAKE_PATH="$FAKE_MACHINE/commands:$FAKE_MACHINE/installed-programs:$FAKE_MACHINE/programs-without-git"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "git: not installed (dotyard doctor fix repairs this)"
  run --separate-stderr dotyard doctor fix --force
  assert_contains "$(cat "$COMMAND_LOG")" "install -y git"
  assert_contains "$output" "  - install git with apt"
}

@test "doctor fix names the hook of a tool that it installed" {
  mkdir -p "$FAKE_HOME/.config/dotyard/hooks"
  echo 'touch "$HOME/hook-ran"' >"$FAKE_HOME/.config/dotyard/hooks/fd.sh"
  printf '%s\n' "[[tools]]" fd >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix --force fd
  assert_exit_code 0
  assert_contains "$output" "run its hook too, with: dotyard link fd"
  assert_nothing_at "$FAKE_HOME/hook-ran"
}

@test "doctor fix is the repair, also with a tool called fix" {
  mkdir "$DOTFILES_REPO/config/fix"
  printf '%s\n' "[[tools]]" fd fix "[[fix.package]]" "apt = -" "brew = -" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix fix --dry-run
  assert_exit_code 0
  assert_contains "$output" "fix: link ~/.config/fix to config/fix"
  assert_not_contains "$output" "fd: "
  run --separate-stderr dotyard doctor fix fix --force
  assert_linked_to_repo "$FAKE_HOME/.config/fix" fix
  assert_nothing_at "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard doctor fix fix fd
  assert_exit_code 2
}
