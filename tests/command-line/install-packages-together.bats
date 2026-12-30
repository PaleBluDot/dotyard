#!/usr/bin/env bats
#
# The packages of several tools are installed with one call of the package manager, and
# dotyard still knows for each tool what it installed.

load ../fake-machine

setup() {
  create_fake_machine
  # The pretend system's own package manager.
  SYSTEM_MANAGER=apt
  if [[ $(uname -s) == Darwin ]]; then
    SYSTEM_MANAGER=brew
  fi
  REMEMBERED_PACKAGES_FILE="$FAKE_HOME/.local/state/dotyard/package-managers"
}

# Adds tools to the dotfiles repo, each with a config folder. Their package has the name
# of the tool. Arguments: the tools.
create_tools() {
  local tool
  for tool in "$@"; do
    mkdir "$DOTFILES_REPO/config/$tool"
    echo "a setting" >"$DOTFILES_REPO/config/$tool/config"
  done
}

# Writes a hook that adds a line to the command log. Argument 1: the tool. The rest: more
# lines for the hook.
create_hook() {
  local tool="$1" hooks_folder="$FAKE_HOME/.config/dotyard/hooks"
  shift
  mkdir -p "$hooks_folder"
  printf '%s\n' "$@" "echo 'hook of $tool' >>'$COMMAND_LOG'" >"$hooks_folder/$tool.sh"
  chmod 755 "$FAKE_HOME/.config" "$FAKE_HOME/.config/dotyard" "$hooks_folder" "$hooks_folder/$tool.sh"
}

# Prints what was installed, a line for each call: only the packages. The lines of the
# hooks from create_hook are printed too.
list_install_calls() {
  sed -n -e "/^$SYSTEM_MANAGER /s/.* install \(-y \)\{0,1\}//p" -e '/^hook of /p' "$COMMAND_LOG"
}

# Checks that a pretend package is installed. Argument 1: the package.
assert_package_installed() {
  if [[ ! -f $FAKE_MACHINE/installed-packages/$1 ]]; then
    fail_test "expected the package $1 to be installed"
  fi
}

@test "link installs the packages of several tools in one call" {
  create_tools one two three
  run --separate-stderr dotyard link one two three
  assert_exit_code 0
  assert_same_text "one three two" "$(list_install_calls)"
  # Every tool still has its own message, and is linked.
  assert_contains "$output" "one: installed one: "
  assert_contains "$output" "two: installed two: "
  assert_linked_to_repo "$FAKE_HOME/.config/two" two
  assert_same_text "git one three two" "$(tools_in_config tools)"

  # Each package belongs to its own tool.
  run --separate-stderr dotyard unlink two
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/two"
  assert_package_installed one
  assert_package_installed three
}

@test "link without a tool installs in one call, and the extra packages in another" {
  create_tools one two
  printf '%s\n' "[[tools]]" "one" "two" "[[packages]]" "$SYSTEM_MANAGER = htop jq" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text $'one two\nhtop jq' "$(list_install_calls)"
  assert_contains "$output" "extra package htop: installed"
  assert_contains "$output" "extra package jq: installed"
  # The extra ones are the user's own.
  assert_not_contains "$(cat "$REMEMBERED_PACKAGES_FILE")" "htop"
  if [[ $SYSTEM_MANAGER == apt ]]; then
    assert_same_text 1 "$(grep -c "^apt .* update$" "$COMMAND_LOG")"
  fi
}

@test "a package that was there already isn't installed or remembered" {
  create_tools one two three
  "$FAKE_MACHINE/commands/$SYSTEM_MANAGER" -y install two
  : >"$COMMAND_LOG"
  dotyard link one two three
  assert_same_text "one three" "$(list_install_calls)"
  assert_not_contains "$(cat "$REMEMBERED_PACKAGES_FILE")" "two"
  dotyard unlink two
  assert_package_installed two
}

@test "a package of two tools belongs to the first one" {
  create_tools one two three
  printf '%s\n' "[[one.package]]" "$SYSTEM_MANAGER = shared first" \
    "[[two.package]]" "$SYSTEM_MANAGER = shared second" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two three
  assert_exit_code 0
  assert_same_text "shared first three second" "$(list_install_calls)"
  assert_same_text 1 "$(grep -c " shared$" "$REMEMBERED_PACKAGES_FILE")"
  assert_contains "$(cat "$REMEMBERED_PACKAGES_FILE")" "one $SYSTEM_MANAGER shared"
}

@test "a wrong package only stops its own tool" {
  create_tools one two three
  printf '%s\n' "[[two.package]]" "$SYSTEM_MANAGER = no-such-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two three
  assert_exit_code 1
  assert_contains "$stderr" "two: installing no-such-package failed"
  assert_not_contains "$stderr" "one: installing"
  assert_contains "$output" "failed: two"
  assert_linked_to_repo "$FAKE_HOME/.config/one" one
  assert_linked_to_repo "$FAKE_HOME/.config/three" three
  assert_nothing_at "$FAKE_HOME/.config/two"
  assert_same_text "git one three" "$(tools_in_config tools)"
  if [[ $SYSTEM_MANAGER == apt ]]; then
    assert_same_text 1 "$(grep -c "^apt .* update$" "$COMMAND_LOG")"
  fi
}

@test "what a failed call did install is remembered" {
  create_tools one two three
  printf '%s\n' "[[three.package]]" "$SYSTEM_MANAGER = fails-halfway-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two three
  assert_exit_code 1
  # one was installed by the call for all, and two after it.
  assert_same_text $'one fails-halfway-package two\nfails-halfway-package\ntwo' "$(list_install_calls)"
  assert_contains "$output" "one: installed one: "
  dotyard unlink one two
  assert_nothing_at "$FAKE_MACHINE/installed-packages/one"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/two"
}

@test "a wrong extra package doesn't stop the other ones" {
  printf '%s\n' "[[packages]]" "$SYSTEM_MANAGER = htop fails-halfway-package jq" >"$DOTYARD_CONFIG_FILE"
  dotyard link git
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "extra package fails-halfway-package: installing it with $SYSTEM_MANAGER failed"
  assert_contains "$output" "extra package htop: installed"
  assert_contains "$output" "extra package jq: installed"
}

@test "a package manager that takes one package gets one at a time" {
  create_fake_cargo
  create_tools one two
  printf '%s\n' "[[one.package]]" "cargo = one" "[[two.package]]" "cargo = two" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two
  assert_exit_code 0
  assert_same_text $'cargo install one\ncargo install two' "$(grep "^cargo install [a-z]" "$COMMAND_LOG")"
}

@test "a hook runs before the packages of the tools after it are installed" {
  create_tools one two three four
  create_hook two
  # Required tools go first.
  dotyard link --required two
  dotyard unlink --force two
  printf '%s\n' "[[required]]" "two" "[[tools]]" "one" "three" "four" >"$DOTYARD_CONFIG_FILE"
  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text $'two\nhook of two\nfour one three' "$(list_install_calls)"
}

@test "a hook that runs last doesn't split the call" {
  create_tools one two three
  create_hook one "# run: last"
  run --separate-stderr dotyard link one two three
  assert_exit_code 0
  assert_same_text $'one three two\nhook of one' "$(list_install_calls)"
}

@test "tools for another platform or for a desktop are left out" {
  skip_on_macos
  create_tools one two three four
  printf '%s\n' "[[tool]]" "platforms = mac" >"$FAKE_MACHINE/program/manifests/two.conf"
  printf '%s\n' "[[tool]]" "gui = true" >"$FAKE_MACHINE/program/manifests/four.conf"
  run --separate-stderr dotyard link one two three four
  assert_exit_code 0
  assert_same_text "one three" "$(list_install_calls)"
  assert_contains "$stderr" "two: not used on"
  assert_contains "$stderr" "four: not used on"
}

@test "Ctrl-C stops the run, and what was installed is remembered" {
  create_tools one two three
  printf '%s\n' "[[three.package]]" "$SYSTEM_MANAGER = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two three
  assert_exit_code 130
  assert_contains "$stderr" "stopped by Ctrl-C; set up in this run: nothing; not finished: one (installed, but not linked yet), the packages of three, two, and what comes after it"
  # Only the package before the stop is there.
  assert_same_text "one $SYSTEM_MANAGER one" "$(cat "$REMEMBERED_PACKAGES_FILE")"
  assert_nothing_at "$FAKE_HOME/.config/one"

  # The next run goes on, and unlink removes the package.
  dotyard link one two
  dotyard unlink one
  assert_nothing_at "$FAKE_MACHINE/installed-packages/one"
}

@test "Ctrl-C while the package manager still finishes says what is installed" {
  skip_on_macos
  create_tools one two
  printf '%s\n' "[[two.package]]" "apt = ctrl-c-finished-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two
  assert_exit_code 130
  assert_contains "$stderr" "not finished: one, two (installed, but not linked yet), and what comes after it"
}

@test "a closed terminal isn't called Ctrl-C, and what was installed is remembered" {
  skip_on_macos
  create_tools one two three
  printf '%s\n' "[[one.package]]" "apt = closed-terminal-package" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link one two three
  assert_exit_code 129
  assert_contains "$stderr" "stopped by a closed terminal or a lost connection; set up in this run: nothing; not finished: one, three, two (installed, but not linked yet)"
  assert_not_contains "$stderr" "Ctrl-C"
  assert_same_text $'one apt closed-terminal-package\nthree apt three\ntwo apt two' "$(cat "$REMEMBERED_PACKAGES_FILE")"
}

@test "a package that the user installs after a stopped run stays the user's" {
  skip_on_macos
  create_tools one two three four
  # The terminal is closed while apt refreshes its lists, so nothing is installed yet.
  # shellcheck disable=SC2016  # the pretend apt fills this in
  echo 'kill -s HUP "$PPID"' >"$FAKE_MACHINE/during-apt-update"
  run --separate-stderr dotyard link one two three four
  assert_exit_code 129
  assert_nothing_at "$FAKE_MACHINE/installed-packages/two"
  rm "$FAKE_MACHINE/during-apt-update"

  "$FAKE_MACHINE/commands/apt" -y install two
  dotyard link one two three four
  assert_same_text $'four apt four\none apt one\nthree apt three' "$(sort "$REMEMBERED_PACKAGES_FILE")"
  dotyard unlink one two three four
  assert_package_installed two
  assert_nothing_at "$FAKE_MACHINE/installed-packages/one"
}

@test "a package that the user installs just before the install command stays the user's" {
  skip_on_macos
  create_tools one two three four
  echo "install_package two" >"$FAKE_MACHINE/during-apt-update"
  run --separate-stderr dotyard link one two three
  assert_exit_code 0
  assert_same_text $'one apt one\nthree apt three' "$(sort "$REMEMBERED_PACKAGES_FILE")"

  # The same for a tool that is installed alone.
  echo "install_package four" >"$FAKE_MACHINE/during-apt-update"
  run --separate-stderr dotyard link four
  assert_exit_code 0
  dotyard unlink one two three four
  assert_package_installed two
  assert_package_installed four
  assert_nothing_at "$FAKE_MACHINE/installed-packages/one"
}

@test "a stopped run doesn't take a package that the user installed meanwhile" {
  skip_on_macos
  create_tools one two three
  # shellcheck disable=SC2016  # the pretend apt fills this in
  printf '%s\n' "install_package two" 'kill -s HUP "$PPID"' >"$FAKE_MACHINE/during-apt-update"
  run --separate-stderr dotyard link one two three
  assert_exit_code 129
  assert_nothing_at "$REMEMBERED_PACKAGES_FILE"
}

@test "unlink keeps a package that another package needs" {
  skip_on_macos
  create_tools one two
  mkdir "$FAKE_MACHINE/needed-by"
  echo one >"$FAKE_MACHINE/needed-by/two"
  dotyard link one two
  run --separate-stderr dotyard unlink two
  assert_exit_code 0
  assert_contains "$output" "two: kept the package two, because other packages need it: one"
  assert_package_installed one
  assert_package_installed two
  assert_nothing_at "$FAKE_HOME/.config/two"

  # Once nothing needs it, it can go: dotyard still knows that it installed it.
  dotyard unlink one
  dotyard unlink two
  assert_nothing_at "$FAKE_MACHINE/installed-packages/two"
}

@test "no password is asked when sudo allows only the package manager without one" {
  skip_on_macos
  create_tools one two
  printf '%s\n' "[[tools]]" "one" "two" "[[packages]]" "apt = htop jq" >"$DOTYARD_CONFIG_FILE"
  touch "$FAKE_MACHINE/sudo-allows-only-apt"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text $'one two\nhtop jq' "$(list_install_calls)"
  assert_not_contains "$stderr" "password"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo -v"
}

@test "the sudo password is asked once, and a refusal is asked once too" {
  skip_on_macos
  create_tools one two three
  run --separate-stderr dotyard link one two
  assert_exit_code 0
  assert_contains "$stderr" "one, two: packages to install with apt; sudo needs your password"
  assert_same_text 1 "$(grep -c "^sudo -v" "$COMMAND_LOG")"

  dotyard unlink one two
  : >"$COMMAND_LOG"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  run --separate-stderr dotyard link one two three
  assert_exit_code 1
  assert_contains "$stderr" "can't install two: needs root, and sudo was refused"
  assert_same_text "sudo -v" "$(grep "^sudo" "$COMMAND_LOG" | grep -v "^sudo -n")"
}

@test "a dry run shows the one call and changes nothing" {
  local files_before
  create_tools one two three
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link one two three --dry-run
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "would run: .* install " <<<"$output")"
  assert_contains "$output" "one three two"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo"
  assert_same_text "" "$(list_install_calls)"
}

@test "the setup screen installs in one call, and shows what and how far it is" {
  skip_without_terminal_support
  create_tools one two
  EXTRA_ENVIRONMENT=(TERM=xterm)
  ln -s "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "git one two fd" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_same_text "fd-find one two" "$(list_install_calls)"
  assert_contains "$output" "Installing 3 packages with apt in one go, this can take a few minutes: fd-find one two"
  assert_contains "$output" "[1/4] fd: installed and linked"
  assert_contains "$output" "[4/4] two: installed and linked"
  assert_same_text 1 "$(grep -c "^sudo -v" "$COMMAND_LOG")"
}
