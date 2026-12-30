#!/usr/bin/env bats
#
# Where dotyard gets a tool's package and links from: the user's dotyard.conf,
# then the manifests that ship with dotyard, then the defaults. Also which
# package manager it uses.

load ../fake-machine

setup() {
  create_fake_machine
  # Start without the user's own changes.
  rm "$DOTYARD_CONF_FILE"
}

# Writes the user's dotyard.conf. Arguments: its lines.
create_dotyard_conf() {
  printf '%s\n' "$@" >"$DOTYARD_CONF_FILE"
}

# Makes a folder with one file in the dotfiles repo.
# Argument 1: the tool. Argument 2: the name of the file.
create_tool_in_repo() {
  mkdir -p "$DOTFILES_REPO/config/$1"
  echo "config of $1" >"$DOTFILES_REPO/config/$1/$2"
}

# Makes a pretend cargo that writes its calls in the command log.
create_fake_cargo() {
  cat >"$FAKE_MACHINE/commands/cargo" <<'EOF'
#!/bin/sh
# A pretend cargo. The package name is the last word, and its program too.
fake_machine="$(dirname "$0")/.."
echo "cargo $*" >>"$fake_machine/command-log"
case "$1 $2" in
  "install --list") ;;
  install*)
    printf '#!/bin/sh\necho 1.0\n' >"$fake_machine/installed-programs/$2"
    chmod 755 "$fake_machine/installed-programs/$2"
    ;;
  uninstall*) rm "$fake_machine/installed-programs/$2" ;;
esac
EOF
  chmod 755 "$FAKE_MACHINE/commands/cargo"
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
  assert_contains "$stderr" "unknown section [[git.lnk]]"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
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
