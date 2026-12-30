#!/usr/bin/env bats
#
# Packages without a config: [[packages]] in dotyard.conf, and doctor's notes about
# what a reinstall would lose.

load ../fake-machine

setup() {
  create_fake_machine
  # The pretend system's own package manager.
  SYSTEM_MANAGER=apt
  if [[ $(uname -s) == Darwin ]]; then
    SYSTEM_MANAGER=brew
  fi
}

# Writes a dotyard.conf with git as its only tool, and lines under [[packages]].
# Arguments: the lines.
write_config_with_packages() {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  printf '%s\n' "[[tools]]" "git" "[[packages]]" "$@" >"$DOTYARD_CONFIG_FILE"
}

# Installs pretend packages as the user would: without dotyard.
# Arguments: the packages.
install_by_hand() {
  local package
  for package in "$@"; do
    "$FAKE_MACHINE/commands/$SYSTEM_MANAGER" -y install "$package"
  done
}

# Says what dpkg-query knows about a pretend package.
# Argument 1: the package. Argument 2: its priority. Argument 3: its section.
# Argument 4: what it depends on.
describe_package() {
  mkdir -p "$FAKE_MACHINE/package-details"
  printf '%s\t%s\t%s\n' "$2" "$3" "$4" >"$FAKE_MACHINE/package-details/$1"
}

# Checks that a pretend package is installed. Argument 1: the package.
assert_package_installed() {
  if [[ ! -f $FAKE_MACHINE/installed-packages/$1 ]]; then
    fail_test "expected the package $1 to be installed"
  fi
}

# ─── Installing ─────────────────────────────────────────────────────────

@test "link installs the missing packages, after the tools" {
  # winget is never on the machines these tests run on.
  write_config_with_packages "$SYSTEM_MANAGER = htop jq" "winget = Some.Package"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_package_installed htop
  assert_package_installed jq
  assert_nothing_at "$FAKE_MACHINE/installed-packages/Some.Package"
  assert_contains "${output#*.gitconfig}" "extra package htop: installed"

  # The second time there is nothing to do.
  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
}

@test "link uses the other package managers of this platform, and no others" {
  skip_on_macos
  create_fake_cargo
  # There is a pretend brew too, but dotyard doesn't use brew on Linux.
  write_config_with_packages "cargo = my-crate" "brew = my-formula"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "cargo install my-crate"
  assert_contains "$stderr" "can't install extra packages with brew here; skipped: my-formula"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/my-formula"

  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" "cargo install my-crate"
}

@test "link with a tool leaves the extra packages out" {
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/htop"
}

@test "a package that fails is in the summary, and the others are installed" {
  write_config_with_packages "$SYSTEM_MANAGER = no-such-package htop"
  # There is only a summary with more than one tool.
  dotyard link git fd
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "extra package no-such-package: installing it with $SYSTEM_MANAGER failed"
  assert_contains "$output" "failed: no-such-package"
  assert_package_installed htop
}

@test "Ctrl-C stops link, and says what was finished" {
  local interrupted_package
  for interrupted_package in ctrl-c-package ctrl-c-alone-package; do
    write_config_with_packages "$SYSTEM_MANAGER = htop $interrupted_package jq"
    # From the first time.
    rm -f "$FAKE_MACHINE/installed-packages/htop"
    run --separate-stderr dotyard link
    assert_exit_code 130
    assert_contains "$stderr" "stopped by Ctrl-C; set up in this run: "
    assert_contains "$stderr" "; not finished: the extra packages htop, $interrupted_package, jq, and what comes after it"
    assert_not_contains "$stderr" "failed"
    assert_nothing_at "$FAKE_MACHINE/installed-packages/jq"
  done
}

@test "Ctrl-C while a tool is installed stops link before the next tool" {
  printf '%s\n' "[[tools]]" "fd" "starship" "[[fd.package]]" "$SYSTEM_MANAGER = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link fd starship
  assert_exit_code 130
  assert_contains "$stderr" "not finished: the packages of fd, starship, and what comes after it"
  assert_not_contains "$output" "starship: "
}

@test "a package that isn't there after installing is an error" {
  write_config_with_packages "$SYSTEM_MANAGER = other-name-package"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "put the exact package name in [[packages]]"
  assert_not_contains "$output" "other-name-package: installed"
}

@test "a refused sudo is asked once, and the packages that need root are skipped" {
  skip_on_macos
  create_fake_cargo
  write_config_with_packages "apt = htop jq" "cargo = my-crate"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "skipped: htop, jq"
  assert_same_text 1 "$(grep -c "^sudo -v" "$COMMAND_LOG")"
  assert_contains "$(cat "$COMMAND_LOG")" "cargo install my-crate"
}

@test "link says nothing about a password when sudo needs none" {
  skip_on_macos
  write_config_with_packages "apt = htop"
  touch "$FAKE_MACHINE/sudo-needs-no-password"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_package_installed htop
  assert_not_contains "$stderr" "password"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo -v"
}

@test "a package that apt holds at its version counts as installed" {
  skip_on_macos
  write_config_with_packages "apt = held-package"
  install_by_hand held-package
  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
}

@test "a scoop package with a version is found after installing" {
  # Makes dotyard think that this is Windows.
  cat >"$FAKE_MACHINE/commands/uname" <<'EOF'
#!/bin/sh
if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi
EOF
  # A pretend scoop. Its list has the name without bucket and version.
  cat >"$FAKE_MACHINE/commands/scoop" <<'EOF'
#!/bin/sh
fake_machine="$(dirname "$0")/.."
echo "scoop $*" >>"$fake_machine/command-log"
case "$1" in
  install) touch "$fake_machine/scoop-has-python" ;;
  list) if [ -f "$fake_machine/scoop-has-python" ]; then echo "python 3.12.1 versions"; fi ;;
esac
EOF
  chmod 755 "$FAKE_MACHINE/commands/uname" "$FAKE_MACHINE/commands/scoop"
  write_config_with_packages "scoop = versions/python@3.12"
  run --separate-stderr dotyard link
  assert_contains "$(cat "$COMMAND_LOG")" "scoop install versions/python@3.12"
  assert_contains "$output" "extra package versions/python@3.12: installed"
}

@test "a dry run shows the packages and installs nothing" {
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run
  assert_exit_code 0
  assert_contains "$output" "install -y htop"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/htop"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "unlink and wipe leave the packages alone" {
  skip_without_terminal_support
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  dotyard link
  dotyard link fd
  # dotyard remembers the package of the tool, and not the extra one.
  local remembered_packages
  remembered_packages="$(cat "$FAKE_HOME/.local/state/dotyard/package-managers")"
  assert_contains "$remembered_packages" "fd"
  assert_not_contains "$remembered_packages" "htop"
  dotyard unlink git
  assert_package_installed htop
  dotyard link git
  # wipe asks for this machine's name.
  run dotyard_with_answer "$(uname -n)" wipe
  assert_exit_code 0
  assert_contains "$output" "unlinked ~/.gitconfig"
  assert_contains "$output" "fd: removed package"
  assert_package_installed htop
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "$SYSTEM_MANAGER = htop"
}

@test "unlink and wipe keep a tool's package that is in [[packages]] too" {
  skip_without_terminal_support
  write_config_with_packages "apt = fd-find"
  dotyard link fd
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_contains "$output" "fd: kept the package fd-find, because it is in [[packages]] in dotyard.conf"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_package_installed fd-find

  # Installed by dotyard again, for wipe.
  "$FAKE_MACHINE/commands/apt" -y remove fd-find
  dotyard link fd
  run dotyard_with_answer "$(uname -n)" wipe
  assert_exit_code 0
  assert_contains "$output" "packages that dotyard installed: none"
  assert_contains "$output" "fd: kept the package fd-find"
  assert_package_installed fd-find
}

@test "a tool's package that apt finishes after Ctrl-C is removed by unlink" {
  skip_on_macos
  printf '%s\n' "[[tools]]" "fd" "[[fd.package]]" "apt = ctrl-c-finished-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link fd
  assert_exit_code 130
  assert_package_installed ctrl-c-finished-package
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/ctrl-c-finished-package"
}

@test "a wrong package name stops link, and doctor shows its line" {
  local wrong_name
  for wrong_name in "--purge" "-" "jq-" "a;b" "*" '$(id)'; do
    write_config_with_packages "$SYSTEM_MANAGER = htop $wrong_name"
    run --separate-stderr dotyard link
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf has an error"
    assert_nothing_at "$FAKE_MACHINE/installed-packages/htop"
    run --separate-stderr dotyard doctor
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf:4: "
    assert_contains "$stderr" "package"
  done
  write_config_with_packages "aptitude = htop"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "unknown key aptitude in [[packages]]"
}

# ─── Doctor's notes ─────────────────────────────────────────────────────

# Repairs what doctor calls a problem, such as a link that isn't there yet. The notes
# aren't problems, so with only those doctor ends with 0.
repair_everything_else() {
  dotyard doctor fix --force
}

@test "doctor lists packages installed by hand, with the line to add" {
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  dotyard link
  install_by_hand jq tree
  local config_before
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  # git belongs to a tool, and htop is in dotyard.conf.
  assert_contains "$output" "aren't in dotyard.conf: 2 (jq, tree)"
  # A second line for the same package manager would be a mistake.
  assert_contains "$output" "replace the $SYSTEM_MANAGER line under [[packages]]"
  assert_contains "$output" $'\n'"$SYSTEM_MANAGER = htop jq tree"$'\n'
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"

  write_config_with_packages "$SYSTEM_MANAGER = htop jq tree"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_not_contains "$output" "installed by hand"
}

@test "doctor knows a package that is listed with its processor" {
  skip_on_macos
  write_config_with_packages "apt = jq:amd64"
  install_by_hand jq
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_not_contains "$output" "installed by hand"
}

@test "doctor doesn't suggest a line for a package manager that link can't use" {
  skip_on_macos
  write_config_with_packages
  "$FAKE_MACHINE/commands/brew" install my-formula
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_not_contains "$output" "my-formula"
}

@test "doctor shows ten of many packages, and all of them with -v" {
  write_config_with_packages
  install_by_hand p01 p02 p03 p04 p05 p06 p07 p08 p09 p10 p11 p12
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" ": 12 (p01, p02, p03, p04, p05, p06, p07, p08, p09, p10 and 2 more)"
  assert_contains "$output" "dotyard doctor -v"
  run --separate-stderr dotyard doctor -v
  assert_exit_code 0
  assert_contains "$output" "put this line under [[packages]]"
  assert_contains "$output" $'\n'"$SYSTEM_MANAGER = p01 p02 p03 p04 p05 p06 p07 p08 p09 p10 p11 p12"$'\n'
}

@test "doctor leaves out what the installer of Debian or Ubuntu put there" {
  skip_on_macos
  write_config_with_packages
  install_by_hand my-app needed-library second-choice login-basics linux-image \
    ubuntu-desktop grub-pc shim-signed g++
  describe_package my-app optional universe/editors ", needed-library:any (>= 1:2.0), first-choice | second-choice, "
  describe_package login-basics required admin ""
  describe_package linux-image optional kernel ""
  describe_package ubuntu-desktop optional universe/metapackages ""
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "aren't in dotyard.conf: 2 (g++, my-app)"
}

@test "doctor lists ignored files that backup.conf doesn't have" {
  mkdir -p "$DOTFILES_REPO/config/dotyard" "$DOTFILES_REPO/config/fd/cache"
  printf '%s\n' "*.key" "cache/" >"$DOTFILES_REPO/.gitignore"
  touch "$DOTFILES_REPO/config/git/one.key" "$DOTFILES_REPO/config/git/two.key" \
    "$DOTFILES_REPO/config/fd/cache/file"
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 3 (config/fd/cache, config/git/one.key, config/git/two.key)"
  # There is no backup.conf yet, so the line needs a section above it.
  assert_contains "$output" $'\n[[dotfiles]]\n'"path = $DOTFILES_REPO/config/fd/cache"$'\n'

  # A listed file, and a folder above one. An entry for another machine doesn't count.
  printf '%s\n' "[[git]]" "path = $DOTFILES_REPO/config/git/one.key" \
    "[[fd]]" "path = $DOTFILES_REPO/config/fd" \
    "[[other]]" "machines = another-machine" "path = $DOTFILES_REPO" \
    >"$DOTFILES_REPO/config/dotyard/backup.conf"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 1 (config/git/two.key)"
  assert_contains "$output" "under a [[section]] for this machine"
  assert_contains "$output" $'\n'"path = $DOTFILES_REPO/config/git/two.key"$'\n'
  assert_not_contains "$output" "[[dotfiles]]"

  # With a mistake in the list, doctor says that it can't tell.
  echo "[[broken]" >>"$DOTFILES_REPO/config/dotyard/backup.conf"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "backup.conf has a mistake in it"
}

@test "doctor can't tell what has a backup when backup refuses a path" {
  mkdir -p "$DOTFILES_REPO/config/dotyard"
  echo "*.key" >"$DOTFILES_REPO/.gitignore"
  touch "$DOTFILES_REPO/one.key"
  repair_everything_else
  local wrong_path
  for wrong_path in "one.key" "$DOTFILES_REPO/config/.." "$DOTFILES_REPO/./one.key"; do
    printf '%s\n' "[[git]]" "path = $wrong_path" >"$DOTFILES_REPO/config/dotyard/backup.conf"
    run --separate-stderr dotyard doctor
    assert_exit_code 0
    assert_contains "$stderr" "can't tell which ignored files have a backup"
    run --separate-stderr dotyard backup "$FAKE_MACHINE/backup"
    assert_exit_code 1
    assert_contains "$stderr" "backup.conf:2: \"$wrong_path\""
    assert_contains "$stderr" "nothing was backed up"
  done
}

@test "doctor says so when it can't read backup.conf or git fails" {
  mkdir -p "$DOTFILES_REPO/config/dotyard"
  touch "$DOTFILES_REPO/config/dotyard/backup.conf"
  chmod 000 "$DOTFILES_REPO/config/dotyard/backup.conf"
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "can't tell which ignored files have a backup"
  rm -f "$DOTFILES_REPO/config/dotyard/backup.conf"
  echo "broken" >"$DOTFILES_REPO/.git/index"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "git can't list the ignored files"
}

@test "doctor shows control characters in a file name as ?" {
  echo "*.key" >"$DOTFILES_REPO/.gitignore"
  touch "$DOTFILES_REPO/"$'a\e[31m\npath = b.key'
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 1 (a?[31m?path = b.key)"
  # The line to copy would have another name in it.
  assert_not_contains "$output" $'\npath = '

  touch "$DOTFILES_REPO/normal.key"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" $'\n'"path = $DOTFILES_REPO/normal.key"$'\n'
}

@test "doctor names an ignored folder once, without what is in it" {
  echo "*.key" >"$DOTFILES_REPO/.gitignore"
  # git prints a folder with only ignored files in it, and then those files too.
  mkdir -p "$DOTFILES_REPO/keys/old"
  touch "$DOTFILES_REPO/keys/one.key" "$DOTFILES_REPO/keys/old/two.key" "$DOTFILES_REPO/keys.key"
  repair_everything_else
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 2 (keys.key, keys)"
}
