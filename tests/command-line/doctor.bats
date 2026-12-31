#!/usr/bin/env bats
#
# dotyard doctor, which changes nothing, and dotyard doctor fix, which repairs what has
# only one right answer.

load ../fake-machine

setup() {
  create_fake_machine
  COMMAND_LINK="$FAKE_HOME/.local/bin/dotyard"
  # Most tests have no terminal, and sudo can't ask for a password then.
  touch "$FAKE_MACHINE/sudo-needs-no-password"
}

# Takes a program away from the machine: dotyard then only finds the other ones.
# Argument 1: its name.
remove_program() {
  local program_path
  rm -f "$FAKE_MACHINE/commands/$1"
  mkdir "$FAKE_MACHINE/other-programs"
  for program_path in /bin/* /usr/bin/* /usr/local/bin/*; do
    if [[ ${program_path##*/} != "$1" ]]; then
      ln -sf "$program_path" "$FAKE_MACHINE/other-programs/"
    fi
  done
  FAKE_PATH="$FAKE_MACHINE/commands:$FAKE_MACHINE/installed-programs:$FAKE_MACHINE/other-programs"
}

# Changes a fixed path in the copy of dotyard under test. The code is in one file, or in
# src/ next to the launcher.
# Argument 1: the path. Argument 2: the new path.
replace_path_in_dotyard() {
  local code_file changed_code
  while IFS= read -r code_file; do
    changed_code="$(sed "s#$1#$2#g" "$code_file")"
    printf '%s\n' "$changed_code" >"$code_file"
  done < <(grep -rlF "$1" "$FAKE_MACHINE/program")
}

# Gives the machine 1Password's signing program, and a gitconfig that includes
# local.gitconfig.
create_signing_program() {
  printf '[include]\n\tpath = local.gitconfig\n' >>"$DOTFILES_REPO/config/git/gitconfig"
  replace_path_in_dotyard /opt/1Password/ "$FAKE_MACHINE/commands/"
  echo "#!/bin/sh" >"$FAKE_MACHINE/commands/op-ssh-sign"
  chmod 755 "$FAKE_MACHINE/commands/op-ssh-sign"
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
  dotyard link git fd
  rm "$FAKE_HOME/.gitconfig" "$FAKE_HOME/.config/fd"
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  chmod go+w "$FAKE_HOME/.config/dotyard"
  sed -e 's/^\[\[settings\]\]$/&\
theme = sea/' -e 's/^\[\[tools\]\]$/&\
gitt\
starship/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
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

@test "doctor names a mistake in the manifest of a tool that only an old config.yml has" {
  echo "required: [glow]" >"$FAKE_HOME/.config/dotyard/config.yml"
  echo "this is a mistake" >>"$FAKE_MACHINE/program/manifests/glow.conf"
  local arguments
  for arguments in "doctor" "doctor fix --force"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_contains "$output$stderr" "manifests/glow.conf"
    assert_not_contains "$output$stderr" "no problems"
    assert_nothing_at "$DOTYARD_CONFIG_FILE"
  done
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
  assert_contains "$output" "Left for you:"
  assert_contains "$stderr" "run: dotyard link fd"
  assert_same_text "$files_before" "$(describe_everything)"
  run --separate-stderr dotyard doctor fix --dry-run --force
  assert_exit_code 1
  assert_contains "$output" "Left for you:"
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
  assert_contains "$output" "Left for you:"
  assert_contains "$output" "run: dotyard link fd"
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
  # Nothing says that the tools are fine, because they weren't checked.
  run --separate-stderr dotyard doctor
  assert_contains "$output" "tools: not checked until dotyard.conf is right"
  assert_not_contains "$output" "tools: no problems"
  run --separate-stderr dotyard doctor fd
  assert_contains "$output" "fd: not checked until dotyard.conf is right"
  assert_not_contains "$output" "[SUCCESS] fd"
}

@test "doctor fix fills in a file with secrets again when its source is newer" {
  local secret_file="$FAKE_HOME/.config/git/ignore"
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  # --force: without a terminal, link gets no new secrets.
  dotyard link --force git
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
  skip_on_macos
  remove_program git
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
  assert_exit_code 1
  assert_contains "$output" "fix: link ~/.config/fix to config/fix"
  assert_not_contains "$output" "fd: "
  run --separate-stderr dotyard doctor fix fix --force
  assert_linked_to_repo "$FAKE_HOME/.config/fix" fix
  assert_nothing_at "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard doctor fix fix fd
  assert_exit_code 2
}

# ─── A tool that was removed without dotyard ────────────────────────────

# Removes a package the way a user would.
# Argument 1: the package.
remove_without_dotyard() {
  "$FAKE_MACHINE/commands/apt" -o none remove -y "$1"
  "$FAKE_MACHINE/commands/brew" uninstall "$1"
}

@test "a tool that was removed without dotyard is left for the user" {
  dotyard link git starship
  dotyard link --required fd
  remove_without_dotyard starship
  remove_without_dotyard fd-find
  : >"$COMMAND_LOG"
  # The second time too: doctor fix must not forget that the user removed them.
  for _ in 1 2; do
    run --separate-stderr dotyard doctor fix --force
    assert_exit_code 1
    assert_contains "$stderr" "starship: removed without dotyard; to install it again: dotyard link starship, to stop using it: dotyard unlink starship"
    assert_not_contains "$(cat "$COMMAND_LOG")" "install -y"
  done
  # Both commands do what doctor says, also for a required tool. The other tool comes off
  # dotyard.conf, and link says so.
  run --separate-stderr dotyard link starship
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "install -y starship"
  assert_contains "$(tools_in_config tools)" "starship"
  assert_contains "$stderr" "[WARN] fd: removed without dotyard, so it isn't in dotyard.conf any more; to install it again, run: dotyard link fd"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard doctor
  assert_not_contains "$stderr" "removed without dotyard"
}

@test "unlink stops using a required tool that was removed without dotyard" {
  dotyard link --required fd
  remove_without_dotyard fd-find
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_not_contains "$stderr" "to install it again"
  assert_same_text "" "$(tools_in_config required)"
  assert_nothing_at "$FAKE_HOME/.config/fd"
}

@test "doctor fix remembers the tools that it installed" {
  dotyard link git
  printf '%s\n' "[[tools]]" git starship >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  remove_without_dotyard starship
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "starship: removed without dotyard"
}

# ─── A repair that can't work ───────────────────────────────────────────

@test "without sudo, a package is left for the user" {
  skip_on_macos
  remove_program sudo
  printf '%s\n' "[[tools]]" starship >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "starship: not installed, and it needs root, and sudo isn't installed"
  assert_not_contains "$stderr" "starship: not installed (dotyard doctor fix repairs this)"
}

@test "without a terminal for sudo's password, a package is left for the user" {
  skip_on_macos
  rm "$FAKE_MACHINE/sudo-needs-no-password"
  printf '%s\n' "[[tools]]" starship >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" "without a terminal sudo can't ask for your password"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y"
  # The other repairs are done.
  assert_linked_to_repo "$FAKE_HOME/.config/starship.toml" starship/starship.toml
}

@test "when sudo is refused, only the repairs without it are done" {
  skip_on_macos
  skip_without_terminal_support
  rm "$FAKE_MACHINE/sudo-needs-no-password"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  printf '%s\n' "[[tools]]" starship >"$DOTYARD_CONFIG_FILE"
  run dotyard_with_answer y doctor fix
  assert_exit_code 1
  assert_contains "$output" "sudo was refused"
  assert_contains "$output" "not repaired: starship: install starship"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y"
  assert_linked_to_repo "$FAKE_HOME/.config/starship.toml" starship/starship.toml
}

@test "without a network, a package is left for the user" {
  skip_on_macos
  # What Linux says when only the computer itself can be reached.
  echo "Iface Destination Gateway" >"$FAKE_MACHINE/route"
  echo "0000 80200000       lo" >"$FAKE_MACHINE/ipv6_route"
  replace_path_in_dotyard /proc/net/ "$FAKE_MACHINE/"
  printf '%s\n' "[[tools]]" starship >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "starship: not installed, and this computer has no network"
}

@test "without 1Password's program, a file with secrets is left for the user" {
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  "$FAKE_MACHINE/commands/apt" -o none install -y git
  printf '%s\n' "[[tools]]" git >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" "it needs op, the program of 1password, which isn't installed; install it, then run: dotyard doctor fix git"
  assert_not_contains "$output" "fill in"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}

@test "without a password manager, doctor names the setting" {
  echo "value: {{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  printf '%s\n' "[[tools]]" git >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 1
  assert_contains "$stderr" "no password manager is chosen; set password_manager under [[settings]] in dotyard.conf to one of: 1password"
  assert_not_contains "$output" "fill in"
  assert_nothing_at "$FAKE_HOME/.config/git/ignore"
}

@test "doctor fix shows how to get a dotfiles repo" {
  mv "$DOTFILES_REPO" "$FAKE_MACHINE/somewhere"
  DOTFILES_REPO=""
  run --separate-stderr dotyard doctor fix
  assert_exit_code 1
  assert_contains "$output" "Left for you:"
  assert_contains "$stderr" "dotyard init --path <folder>"
}

# ─── The user's own local.gitconfig ─────────────────────────────────────

@test "doctor fix never replaces a local.gitconfig of the user" {
  local signing_file="$DOTFILES_REPO/config/git/local.gitconfig" own_text
  skip_on_macos
  create_signing_program
  # A file of the user's own, and dotyard's file with a line of the user in it.
  for own_text in $'[user]\n\temail = me@example.com' \
    $'# GENERATED FILE: do not edit. dotfiles writes this for this machine\'s OS.\n[user]\n\temail = me@example.com'; do
    printf '%s\n' "$own_text" >"$signing_file"
    run --separate-stderr dotyard doctor fix --force
    assert_file_text "$signing_file" "$own_text"
    assert_contains "$stderr" "add this line to it: [gpg \"ssh\"] program = $FAKE_MACHINE/commands/op-ssh-sign"
  done
  # git understands that line, and then there is nothing left to say.
  echo "[gpg \"ssh\"] program = $FAKE_MACHINE/commands/op-ssh-sign" >>"$signing_file"
  run --separate-stderr dotyard doctor
  assert_not_contains "$stderr" "git signing"
}

@test "doctor fix keeps a line added to dotyard's own local.gitconfig" {
  local signing_file="$DOTFILES_REPO/config/git/local.gitconfig" text_with_own_line
  skip_on_macos
  create_signing_program
  dotyard doctor fix --force
  assert_contains "$(cat "$signing_file")" "GENERATED FILE"
  # Without a line of the user, an old path is corrected.
  sed 's#program = .*#program = /old/place/op-ssh-sign#' "$signing_file" >"$FAKE_MACHINE/old-text"
  cp "$FAKE_MACHINE/old-text" "$signing_file"
  dotyard doctor fix --force
  assert_contains "$(cat "$signing_file")" "program = $FAKE_MACHINE/commands/op-ssh-sign"
  # With one, it stays.
  printf '[user]\n\temail = me@example.com\n' >>"$FAKE_MACHINE/old-text"
  cp "$FAKE_MACHINE/old-text" "$signing_file"
  text_with_own_line="$(cat "$signing_file")"
  run --separate-stderr dotyard doctor fix --force
  assert_file_text "$signing_file" "$text_with_own_line"
}
