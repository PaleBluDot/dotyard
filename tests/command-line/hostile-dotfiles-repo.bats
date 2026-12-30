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

@test "a real program is still found, with its path and version" {
  create_tool_in_repo my-own-tool
  create_fake_command my-own-tool <<'EOF'
#!/bin/sh
echo "my-own-tool 4.32.0"
EOF
  run --separate-stderr dotyard status my-own-tool
  assert_exit_code 0
  assert_contains "$output" "installed:  $FAKE_MACHINE/commands/my-own-tool"
  assert_contains "$output" "version:    4.32.0"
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
