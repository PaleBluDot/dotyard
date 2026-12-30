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

@test "link with a tool leaves the extra packages out" {
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/htop"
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
  dotyard unlink git
  assert_package_installed htop
  dotyard link git
  # wipe asks for this machine's name.
  run dotyard_with_answer "$(uname -n)" wipe
  assert_exit_code 0
  assert_contains "$output" "unlinked ~/.gitconfig"
  assert_package_installed htop
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "$SYSTEM_MANAGER = htop"
}

@test "a wrong package name is reported with its line, and nothing is installed" {
  local wrong_name
  for wrong_name in "--purge" "-" "a;b" "*" '$(id)'; do
    write_config_with_packages "$SYSTEM_MANAGER = htop $wrong_name"
    run --separate-stderr dotyard link
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf:4: \"$wrong_name\" can't be the name of a package"
    assert_nothing_at "$FAKE_MACHINE/installed-packages/htop"
  done
  write_config_with_packages "aptitude = htop"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "dotyard.conf:4: unknown key aptitude in [[packages]]"
}

# ─── Doctor's notes ─────────────────────────────────────────────────────

@test "doctor lists packages installed by hand, with the line to add" {
  write_config_with_packages "$SYSTEM_MANAGER = htop"
  dotyard link
  install_by_hand jq tree
  local config_before
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  # git belongs to a tool, and htop is in dotyard.conf.
  assert_contains "$output" "aren't in dotyard.conf: 2 (jq, tree)"
  assert_contains "$output" "$SYSTEM_MANAGER = htop jq tree"
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"

  write_config_with_packages "$SYSTEM_MANAGER = htop jq tree"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_not_contains "$output" "installed by hand"
}

@test "doctor shows ten of many packages, and all of them with -v" {
  write_config_with_packages
  install_by_hand p01 p02 p03 p04 p05 p06 p07 p08 p09 p10 p11 p12
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" ": 12 (p01, p02, p03, p04, p05, p06, p07, p08, p09, p10 and 2 more)"
  assert_contains "$output" "dotyard doctor -v"
  run --separate-stderr dotyard doctor -v
  assert_exit_code 0
  assert_contains "$output" "$SYSTEM_MANAGER = p01 p02 p03 p04 p05 p06 p07 p08 p09 p10 p11 p12"
}

@test "doctor lists ignored files that backup.conf doesn't have" {
  mkdir -p "$DOTFILES_REPO/config/dotyard" "$DOTFILES_REPO/config/fd/cache"
  printf '%s\n' "*.key" "cache/" >"$DOTFILES_REPO/.gitignore"
  touch "$DOTFILES_REPO/config/git/one.key" "$DOTFILES_REPO/config/git/two.key" \
    "$DOTFILES_REPO/config/fd/cache/file"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 3 (config/fd/cache, config/git/one.key, config/git/two.key)"

  # A listed file, and a folder above one. An entry for another machine doesn't count.
  printf '%s\n' "[[git]]" "path = $DOTFILES_REPO/config/git/one.key" \
    "[[fd]]" "path = $DOTFILES_REPO/config/fd" \
    "[[other]]" "machines = another-machine" "path = $DOTFILES_REPO" \
    >"$DOTFILES_REPO/config/dotyard/backup.conf"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$output" "a reinstall would lose them: 1 (config/git/two.key)"

  # With a mistake in the list, doctor says that it can't tell.
  echo "[[broken]" >>"$DOTFILES_REPO/config/dotyard/backup.conf"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "backup.conf has a mistake in it"
}
