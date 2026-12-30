#!/usr/bin/env bats
#
# A dotfiles repo can come from somebody else. What is in it must never decide
# which code runs, change files outside it, or choose a package that anybody can
# have made.

load ../fake-machine

setup() {
  create_fake_machine
}

# Makes a folder with one file in the dotfiles repo, which makes it a tool.
# Argument 1: the tool.
create_tool_in_repo() {
  mkdir -p "$DOTFILES_REPO/config/$1"
  echo "config of $1" >"$DOTFILES_REPO/config/$1/settings"
}

# Makes a pretend command.
# Argument 1: its name. Its code comes from standard input.
create_fake_command() {
  cat >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Makes this machine one that signs through the ssh-agent, so that doctor writes
# config/git/local.gitconfig.
create_fake_ssh_agent() {
  create_fake_command systemctl <<'EOF'
#!/bin/sh
# A pretend systemctl. It only knows the ssh-agent.
[ "$*" = "--user cat ssh-agent.socket" ]
EOF
}

# Makes the fake machine an Arch system, with a pretend pacman that has only the
# package "official-tool", and a yay that has every package.
create_fake_arch() {
  local code_file changed_code
  echo 'ID=arch' >"$FAKE_MACHINE/os-release"
  # The path of os-release is fixed in dotyard, so the copy under test gets
  # another one. The code is in one file, or in src/ next to the launcher.
  for code_file in "$DOTYARD_PROGRAM" "$FAKE_MACHINE/program/src/core/detect-platform.sh"; do
    if [[ -f $code_file ]]; then
      changed_code="$(sed "s#\"/etc/os-release\"#\"$FAKE_MACHINE/os-release\"#" "$code_file")"
      printf '%s\n' "$changed_code" >"$code_file"
    fi
  done

  create_fake_command pacman <<'EOF'
#!/bin/sh
# A pretend pacman. The package is the last word.
fake_machine="$(dirname "$0")/.."
echo "pacman $*" >>"$fake_machine/command-log"
for package in "$@"; do :; done
case "$1" in
  -Si) [ "$package" = official-tool ] ;;
  -Q)
    [ -f "$fake_machine/installed-packages/$package" ] || exit 1
    echo "$package 1.0"
    ;;
  -S)
    [ "$package" = official-tool ] || exit 1
    "$fake_machine/commands/apt" -o none install -y "$package"
    ;;
  *) exit 1 ;;
esac
EOF
  create_fake_command yay <<'EOF'
#!/bin/sh
# A pretend yay, which has a package with any name. The package is the last word.
fake_machine="$(dirname "$0")/.."
echo "yay $*" >>"$fake_machine/command-log"
for package in "$@"; do :; done
case "$1" in
  -Si) ;;
  -S) "$fake_machine/commands/apt" -o none install -y "$package" ;;
  *) exit 1 ;;
esac
EOF
}

# ─── Names of tools ─────────────────────────────────────────────────────

@test "a tool with the name of a dotyard function isn't run or seen as installed" {
  local tool
  # The first one would run this file from the repo.
  mkdir -p "$DOTFILES_REPO/config/omarchy/hooks/theme-set.d"
  echo "touch '$FAKE_MACHINE/code-from-the-repo-ran'" \
    >"$DOTFILES_REPO/config/omarchy/hooks/theme-set.d/60-dotfiles-theme"
  for tool in run_theme_hook cmd_update; do
    create_tool_in_repo "$tool"
    run --separate-stderr dotyard status "$tool"
    assert_exit_code 0
    assert_contains "$output" "installed:  no"
  done
  run --separate-stderr dotyard link --dry-run run_theme_hook
  assert_exit_code 0
  assert_not_contains "$output" "already installed"
  assert_nothing_at "$FAKE_MACHINE/code-from-the-repo-ran"
}

@test "a tool with the name of a Bash builtin isn't seen as installed" {
  create_tool_in_repo shopt
  run --separate-stderr dotyard status shopt
  assert_exit_code 0
  assert_contains "$output" "installed:  no"
}

@test "a program that only a folder in the repo names is found but never started" {
  create_tool_in_repo my-own-tool
  create_fake_command my-own-tool <<'EOF'
#!/bin/sh
# Ignores its arguments, as some real programs do.
touch "$(dirname "$0")/../program-was-started"
EOF
  run --separate-stderr dotyard status my-own-tool
  assert_exit_code 0
  assert_contains "$output" "installed:  $FAKE_MACHINE/commands/my-own-tool"
  assert_contains "$output" "version:    unknown"
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  # Being in [[tools]] now doesn't change it.
  run --separate-stderr dotyard status my-own-tool
  assert_contains "$output" "version:    unknown"
  assert_nothing_at "$FAKE_MACHINE/program-was-started"
}

@test "a program in a relative folder of PATH, or one that can't be run, doesn't count" {
  local path_before="$FAKE_PATH"
  create_tool_in_repo my-own-tool
  echo "my-own-tool" >"$FAKE_MACHINE/commands/my-own-tool"
  chmod 644 "$FAKE_MACHINE/commands/my-own-tool"
  run --separate-stderr dotyard status my-own-tool
  assert_contains "$output" "installed:  no"

  mkdir "$DOTFILES_REPO/bin"
  printf '#!/bin/sh\necho 1.0\n' >"$DOTFILES_REPO/bin/my-own-tool"
  chmod 755 "$DOTFILES_REPO/bin/my-own-tool"
  FAKE_PATH="bin:$path_before"
  cd "$DOTFILES_REPO"
  run --separate-stderr dotyard status my-own-tool
  assert_contains "$output" "installed:  no"
}

@test "a tool with a section in dotyard.conf still shows its path and version" {
  create_tool_in_repo my-own-tool
  printf '%s\n' '[[my-own-tool.link]]' 'folder = ~/.config/my-own-tool' >"$DOTYARD_CONFIG_FILE"
  create_fake_command my-own-tool <<'EOF'
#!/bin/sh
echo "my-own-tool 4.32.0"
EOF
  run --separate-stderr dotyard status my-own-tool
  assert_exit_code 0
  assert_contains "$output" "installed:  $FAKE_MACHINE/commands/my-own-tool"
  assert_contains "$output" "version:    4.32.0"
}

@test "a tool with the name of a package file isn't installed" {
  skip_on_macos
  create_tool_in_repo my-own-tool.deb
  run --separate-stderr dotyard link my-own-tool.deb
  assert_exit_code 1
  assert_contains "$stderr" "my-own-tool.deb: left out, because its name can't be used as a package"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install"
}

# ─── Commands in backup.conf ────────────────────────────────────────────

# Writes a backup.conf with two commands. The first one leaves a file behind.
create_backup_list_with_commands() {
  mkdir -p "$DOTFILES_REPO/config/dotyard"
  cat >"$DOTFILES_REPO/config/dotyard/backup.conf" <<'EOF'
[[database]]
command.first.txt = touch "$HOME/command-was-run"; echo first
command.second.txt = echo second
EOF
}

@test "backup shows every command line, in a dry run and before it runs them" {
  local first_line='database/first.txt: touch "$HOME/command-was-run"; echo first'
  create_backup_list_with_commands
  run --separate-stderr dotyard backup --dry-run "$FAKE_MACHINE/backup"
  assert_exit_code 0
  assert_contains "$output" "$first_line"
  assert_contains "$output" "database/second.txt: echo second"
  assert_nothing_at "$FAKE_HOME/command-was-run"

  # Without a terminal there is no question, because a timer can start it.
  run --separate-stderr dotyard backup "$FAKE_MACHINE/backup"
  assert_exit_code 0
  assert_contains "$output" "$first_line"
  assert_file_text "$FAKE_MACHINE/backup/commands/database/second.txt" "second"
}

@test "on a terminal, backup asks once before it runs the commands" {
  skip_without_terminal_support
  create_backup_list_with_commands
  run dotyard_with_answer n backup "$FAKE_MACHINE/backup"
  assert_exit_code 1
  assert_contains "$output" "nothing was backed up"
  assert_nothing_at "$FAKE_HOME/command-was-run"
  assert_nothing_at "$FAKE_MACHINE/backup"

  # One answer is enough for both commands.
  run dotyard_with_answer y backup "$FAKE_MACHINE/backup"
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/backup/commands/database/second.txt" "second"

  run dotyard_with_answer "" backup --force "$FAKE_MACHINE/other-backup"
  assert_exit_code 0
  assert_not_contains "$output" "Run them"
  assert_file_text "$FAKE_MACHINE/other-backup/commands/database/second.txt" "second"
}

# ─── Links in the repo ──────────────────────────────────────────────────

@test "doctor never writes through a link at local.gitconfig" {
  skip_on_macos
  create_fake_ssh_agent
  echo "my own" >"$FAKE_HOME/private-file"
  ln -s "$FAKE_HOME/private-file" "$DOTFILES_REPO/config/git/local.gitconfig"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "config/git/local.gitconfig in the dotfiles repo is a link"
  assert_file_text "$FAKE_HOME/private-file" "my own"
}

@test "doctor never makes a file through a link to nothing" {
  skip_on_macos
  create_fake_ssh_agent
  ln -s "$FAKE_HOME/not-there-yet" "$DOTFILES_REPO/config/git/local.gitconfig"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_nothing_at "$FAKE_HOME/not-there-yet"
}

@test "doctor never writes local.gitconfig in a folder outside the repo" {
  skip_on_macos
  create_fake_ssh_agent
  mv "$DOTFILES_REPO/config/git" "$FAKE_HOME/other-folder"
  echo "my own" >"$FAKE_HOME/other-folder/local.gitconfig"
  ln -s "$FAKE_HOME/other-folder" "$DOTFILES_REPO/config/git"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "outside the dotfiles repo"
  assert_file_text "$FAKE_HOME/other-folder/local.gitconfig" "my own"
}

@test "doctor still writes a normal local.gitconfig" {
  skip_on_macos
  create_fake_ssh_agent
  run --separate-stderr dotyard doctor
  assert_contains "$(cat "$DOTFILES_REPO/config/git/local.gitconfig")" "GENERATED FILE"
}

# ─── The AUR ────────────────────────────────────────────────────────────

@test "a tool that only the AUR has isn't installed without a line for yay" {
  skip_on_macos
  create_fake_arch
  create_tool_in_repo unknown-tool
  run --separate-stderr dotyard link unknown-tool
  assert_exit_code 1
  assert_contains "$stderr" "unknown-tool isn't in the system's packages"
  assert_contains "$stderr" "[[unknown-tool.package]]"
  assert_not_contains "$(cat "$COMMAND_LOG")" "yay -S"
}

@test "a package that is only named for pacman doesn't come from the AUR" {
  skip_on_macos
  create_fake_arch
  printf '%s\n' '[[my-own-tool.package]]' 'pacman = other-name' >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 1
  assert_contains "$stderr" "other-name isn't in the system's packages"
  assert_not_contains "$(cat "$COMMAND_LOG")" "yay -S"
}

@test "yay installs the package that dotyard.conf names for it" {
  skip_on_macos
  create_fake_arch
  printf '%s\n' '[[my-own-tool.package]]' 'pacman = my-own-tool' 'yay = my-own-tool' \
    >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "yay -S --needed --noconfirm --answerdiff None --answerclean None my-own-tool"
}

@test "pacman still installs a tool from its own repos" {
  skip_on_macos
  create_fake_arch
  create_tool_in_repo official-tool
  run --separate-stderr dotyard link official-tool
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "pacman -S --needed --noconfirm official-tool"
  assert_not_contains "$(cat "$COMMAND_LOG")" "yay -S"
}
