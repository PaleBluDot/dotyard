#!/usr/bin/env bats
#
# Where dotyard gets a tool's package and links from: the user's dotyard.conf,
# then the manifests that ship with dotyard, then the defaults. Also which
# package manager it uses.

load ../fake-machine

setup() {
  create_fake_machine
  # Use the shipped manifests, not the ones with other links for the tests.
  cp "$PROJECT_FOLDER"/manifests/{git,starship,fd}.conf "$FAKE_MACHINE/program/manifests/"
}

# Writes the user's dotyard.conf. Arguments: its lines.
create_dotyard_conf() {
  printf '%s\n' "$@" >"$DOTYARD_CONFIG_FILE"
}

# Makes a folder with one file in the dotfiles repo.
# Argument 1: the tool. Argument 2: the name of the file.
create_tool_in_repo() {
  mkdir -p "$DOTFILES_REPO/config/$1"
  echo "config of $1" >"$DOTFILES_REPO/config/$1/$2"
}

# Skips a test that uses the names of Debian's packages on another system.
skip_unless_debian() {
  if ! grep -q '^ID=debian\|^ID_LIKE=.*debian\|^ID=ubuntu' /etc/os-release 2>/dev/null; then
    skip "only for Debian and Ubuntu"
  fi
}

# ─── The three sources ──────────────────────────────────────────────────

@test "the default links the whole folder and installs a package with that name" {
  create_tool_in_repo my-own-tool settings
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/my-own-tool" my-own-tool
  assert_contains "$(cat "$COMMAND_LOG")" "my-own-tool"
}

@test "a shipped manifest goes before the default" {
  # fd's manifest links only the ignore file.
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/fd/ignore" fd/ignore
  assert_repo_unchanged
}

@test "dotyard.conf goes before a shipped manifest, one field at a time" {
  skip_unless_debian
  create_dotyard_conf '[[fd.link]]' 'folder = ~/elsewhere'
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/elsewhere" fd
  assert_nothing_at "$FAKE_HOME/.config/fd"
  # The package still comes from the manifest.
  assert_contains "$(cat "$COMMAND_LOG")" "install -y fd-find"
}

@test "a tool that is only in dotyard.conf counts" {
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = my-package' 'brew = my-package' \
    '[[my-own-tool.tool]]' 'command = my-package'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "my-package"
  assert_contains "$(tools_in_config tools)" "my-own-tool"
}

@test "a manifest for a tool the user doesn't have does nothing" {
  run --separate-stderr dotyard list tools
  assert_same_text "fd
git
starship" "$output"
}

@test "folders that aren't tools aren't listed" {
  create_tool_in_repo shell aliases
  create_tool_in_repo theme colors
  create_tool_in_repo op server.json
  run --separate-stderr dotyard list tools
  assert_same_text "fd
git
starship" "$output"
  run --separate-stderr dotyard link shell
  assert_exit_code 2
  # A hook or a section doesn't change that, and neither does a hook with a name
  # that no tool can have.
  mkdir -p "$FAKE_HOME/.config/dotyard/hooks"
  touch "$FAKE_HOME/.config/dotyard/hooks/shell.sh" "$FAKE_HOME/.config/dotyard/hooks/my tool.sh"
  create_dotyard_conf '[[theme.link]]' 'colors = ~/colors'
  run --separate-stderr dotyard list tools
  assert_same_text "fd
git
starship" "$output"
}

@test "a tool's name can have dots in it" {
  echo "--flag" >"$DOTFILES_REPO/config/my.tool.conf"
  create_dotyard_conf '[[my.tool.conf.link]]' 'folder = ~/.my.tool.conf' \
    '[[my.tool.conf.package]]' 'apt = -' 'brew = -'
  run --separate-stderr dotyard link my.tool.conf
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.my.tool.conf" my.tool.conf
}

@test "a link for this platform goes before the one for every platform" {
  create_tool_in_repo my-own-tool settings
  create_dotyard_conf '[[my-own-tool.link]]' 'settings = ~/for-all' \
    '[[my-own-tool.link.linux]]' 'settings = ~/for-this-one' \
    '[[my-own-tool.link.mac]]' 'settings = ~/for-this-one' \
    '[[my-own-tool.link.windows]]' 'settings = ~/for-windows'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/for-this-one" my-own-tool/settings
  assert_nothing_at "$FAKE_HOME/for-all"
  assert_nothing_at "$FAKE_HOME/for-windows"
}

@test "a link to a file the repo doesn't have is skipped" {
  create_dotyard_conf '[[git.link]]' 'gitconfig = ~/.gitconfig' 'no-such-file = ~/.no-such-file'
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_nothing_at "$FAKE_HOME/.no-such-file"
}

@test "a mistake in dotyard.conf stops the run before anything changes" {
  create_dotyard_conf '[[git.lnk]]' 'gitconfig = ~/.gitconfig'
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "run dotyard doctor"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a mistake in a shipped manifest stops the run and is shown" {
  # A wrong value on line 2, and an unknown section on line 1 of another one.
  printf '%s\n' '[[link]]' 'ignore = fd/ignore' >"$FAKE_MACHINE/program/manifests/fd.conf"
  echo '[[lnk]]' >"$FAKE_MACHINE/program/manifests/git.conf"
  run --separate-stderr dotyard link starship
  assert_exit_code 1
  assert_contains "$stderr" "manifests/fd.conf:2: \"fd/ignore\" must start with"
  assert_contains "$stderr" "manifests/git.conf:1: unknown section [[lnk]]"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
  assert_nothing_at "$FAKE_HOME/.config/starship"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "manifests/git.conf:1: unknown section [[lnk]]"
}

@test "without dotyard's manifests the run stops" {
  rm -r "$FAKE_MACHINE/program/manifests"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "manifests/"
  assert_nothing_at "$FAKE_HOME/.config/git"
  run --separate-stderr dotyard --help
  assert_exit_code 0
}

@test "the manifests are also found in ../share/dotyard" {
  mkdir -p "$FAKE_MACHINE/share/dotyard"
  mv "$FAKE_MACHINE/program/manifests" "$FAKE_MACHINE/share/dotyard/manifests"
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/fd/ignore" fd/ignore
}

# ─── Packages ───────────────────────────────────────────────────────────

@test "a list of packages is installed and removed together" {
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = first second' 'brew = first second'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/installed-packages/first" ""
  assert_file_text "$FAKE_MACHINE/installed-packages/second" ""
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/first"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/second"
}

@test "the system's package manager goes before cargo" {
  create_fake_cargo
  create_dotyard_conf '[[my-own-tool.package]]' 'cargo = my-own-tool' 'apt = my-own-tool' 'brew = my-own-tool'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" "cargo install my-own-tool"
}

@test "unlink uses the package manager that installed the tool" {
  create_fake_cargo
  create_dotyard_conf '[[my-own-tool.package]]' 'cargo = my-own-tool'
  dotyard link my-own-tool
  assert_contains "$(cat "$COMMAND_LOG")" "cargo install my-own-tool"
  # From here on the system's own package manager has it too.
  create_dotyard_conf '[[my-own-tool.package]]' 'cargo = my-own-tool' 'apt = my-own-tool' 'brew = my-own-tool'
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "cargo uninstall my-own-tool"
  assert_not_contains "$(cat "$COMMAND_LOG")" "remove -y my-own-tool"
}

@test "unlink removes what dotyard installed, also when the manifest has changed" {
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = old-package' 'brew = old-package' \
    '[[my-own-tool.tool]]' 'command = old-package'
  dotyard link my-own-tool
  # The user has the new package already.
  "$FAKE_MACHINE/commands/apt" -o none install -y new-package
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = new-package' 'brew = new-package' \
    '[[my-own-tool.tool]]' 'command = new-package'
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/old-package"
  assert_file_text "$FAKE_MACHINE/installed-packages/new-package" ""
}

@test "of a list of packages, unlink leaves the ones the user already had" {
  "$FAKE_MACHINE/commands/apt" -o none install -y first
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = first second' 'brew = first second'
  dotyard link my-own-tool
  assert_file_text "$FAKE_MACHINE/installed-packages/second" ""
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/installed-packages/first" ""
  assert_nothing_at "$FAKE_MACHINE/installed-packages/second"
}

@test "a package is remembered when the one after it can't be installed" {
  skip_unless_debian
  # An apt that can't install "broken". It leaves the rest to the pretend one.
  mkdir "$FAKE_MACHINE/real-commands"
  mv "$FAKE_MACHINE/commands/apt" "$FAKE_MACHINE/real-commands/apt"
  cat >"$FAKE_MACHINE/commands/apt" <<'EOF'
#!/bin/sh
case "$*" in *broken*) exit 1 ;; esac
exec "$(dirname "$0")/../real-commands/apt" "$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/apt"
  create_dotyard_conf '[[my-own-tool.package]]' 'apt = first broken'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 1
  assert_file_text "$FAKE_MACHINE/installed-packages/first" ""
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/first"
}

@test "unlink goes on when the package manager that installed the tool is gone" {
  create_fake_cargo
  create_tool_in_repo my-own-tool settings
  create_dotyard_conf '[[my-own-tool.package]]' 'cargo = my-own-tool' '[[my-own-tool.link]]' 'folder = ~/my-own-tool'
  dotyard link my-own-tool
  assert_linked_to_repo "$FAKE_HOME/my-own-tool" my-own-tool
  rm "$FAKE_MACHINE/commands/cargo"
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_contains "$output" "cargo doesn't have the package my-own-tool any more, or isn't here"
  assert_nothing_at "$FAKE_HOME/my-own-tool"
  # It is forgotten: a second unlink doesn't name cargo again.
  run --separate-stderr dotyard unlink my-own-tool
  assert_exit_code 0
  assert_not_contains "$output" "cargo"
}

@test "a tool that no package manager here has is skipped" {
  create_tool_in_repo my-own-tool settings
  create_dotyard_conf '[[my-own-tool.package]]' 'pacman = my-own-tool' 'winget = my-own-tool'
  run --separate-stderr dotyard link my-own-tool
  assert_exit_code 0
  assert_contains "$stderr" "not used on"
  assert_nothing_at "$FAKE_HOME/.config/my-own-tool"
}

# ─── The user's files ───────────────────────────────────────────────────

@test "a user's own file is kept when a manifest links something in its place" {
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  echo "other" >"$FAKE_HOME/.config/fd/other"
  run --separate-stderr dotyard link fd
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  run --separate-stderr dotyard unlink fd
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_file_text "$FAKE_HOME/.config/fd/other" "other"
  assert_repo_unchanged
}

@test "a wrong path in dotyard.conf stops the run before anything changes" {
  local wrong_line files_before
  for wrong_line in 'ignore = ~/' 'ignore = ~/.config' 'ignore = ~/.config/' "ignore = $FAKE_HOME" \
    'ignore = ~/../other' 'ignore = ~/a//b' 'ignore = $HOME/.config/../x' 'ignore = ignore' \
    '../../ignore = ~/x' 'a/../ignore = ~/x' '/etc/passwd = ~/x'; do
    create_dotyard_conf '[[git.link]]' "$wrong_line"
    files_before="$(describe_home_and_repo)"
    run --separate-stderr dotyard link --force git
    assert_exit_code 1
    assert_contains "$stderr" "run dotyard doctor"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done
}

@test "a wrong package in dotyard.conf stops the run before anything runs" {
  local wrong_package
  for wrong_package in 'htop-' '-o=x' 'fd -o=x' '- fd' '*' 'fd?' 'f[d]'; do
    create_dotyard_conf '[[fd.package]]' "apt = $wrong_package"
    run --separate-stderr dotyard link fd
    assert_exit_code 1
    assert_contains "$stderr" "run dotyard doctor"
    assert_same_text "" "$(cat "$COMMAND_LOG")"
  done
}

@test "--force never deletes ~/.config, also through a link to the home folder" {
  ln -s "$FAKE_HOME" "$FAKE_HOME/same-home"
  echo "my own" >"$FAKE_HOME/.config/my-file"
  create_dotyard_conf '[[git.link]]' 'ignore = ~/same-home/.config'
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "never deleted"
  assert_file_text "$FAKE_HOME/.config/my-file" "my own"
}

@test "a config at none of the paths in the manifest: link, doctor and status say so" {
  # bash's manifest knows bashrc, without a dot.
  create_tool_in_repo bash .bashrc
  run --separate-stderr dotyard link bash
  assert_exit_code 0
  assert_contains "$stderr" "[WARN] bash: nothing is linked. Your repo has config/bash, but dotyard looked for: config/bash/bashrc, config/shell/profile."
  assert_nothing_at "$FAKE_HOME/.bashrc"
  local arguments
  # Without the other problems of a new machine.
  dotyard link git
  run --separate-stderr dotyard doctor fix --force
  assert_exit_code 0
  assert_contains "$output" "no errors left, but a config isn't linked; see the warning above"
  for arguments in "doctor" "doctor bash"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 0
    assert_contains "$stderr" "[WARN] bash: nothing is linked."
    assert_contains "$output" "no errors, but a config isn't linked; see the warning above"
    assert_not_contains "$output" "all checks passed"
    assert_not_contains "$output" "no problems in"
  done
  run --separate-stderr dotyard status
  assert_same_text "false" "$(awk '$1 == "bash" { print $NF }' <<<"$output")"

  # One of the paths is enough.
  mv "$DOTFILES_REPO/config/bash/.bashrc" "$DOTFILES_REPO/config/bash/bashrc"
  run --separate-stderr dotyard link bash
  assert_not_contains "$stderr" "nothing is linked"
  assert_linked_to_repo "$FAKE_HOME/.bashrc" bash/bashrc
  run --separate-stderr dotyard status
  assert_same_text "true" "$(awk '$1 == "bash" { print $NF }' <<<"$output")"
}

@test "a tool without a config, or with an empty [[link]], gives no warning" {
  create_tool_in_repo my-own-tool settings
  create_dotyard_conf '[[tools]]' bash my-own-tool '[[my-own-tool.link]]'
  run --separate-stderr dotyard link bash my-own-tool
  assert_exit_code 0
  assert_not_contains "$stderr" "nothing is linked"
}
