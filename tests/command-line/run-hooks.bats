#!/usr/bin/env bats
#
# When dotyard runs a hook of the user, when it refuses, and what a hook gets and
# gives back. The hooks here are made up: dotyard comes with none.

load ../fake-machine

setup() {
  create_fake_machine
  HOOKS="$FAKE_HOME/.config/dotyard/hooks"
  mkdir -p "$HOOKS"
  chmod 755 "$FAKE_HOME/.config" "$FAKE_HOME/.config/dotyard" "$HOOKS"
}

# Writes a hook that only its owner can change, and that may run.
# Argument 1: its file name. The rest: its lines.
create_hook() {
  local hook_path="$HOOKS/$1"
  shift
  printf '%s\n' "$@" >"$hook_path"
  chmod 755 "$hook_path"
}

# Checks that the hook of git, which prints "hook ran", is refused.
# Argument 1: a part of the message.
assert_git_hook_is_refused() {
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "hook ran"
  assert_contains "$stderr" "$1"
}

# ─── Only the user's own file ───────────────────────────────────────────

@test "a hook that others can write to doesn't run" {
  create_hook git.sh 'echo "hook ran"'
  chmod 757 "$HOOKS/git.sh"
  assert_git_hook_is_refused "chmod go-w ~/.config/dotyard/hooks/git.sh"
}

@test "a hook that its group can write to doesn't run" {
  create_hook git.sh 'echo "hook ran"'
  # Also when the group has the user's own name, as in the test images.
  chmod 775 "$HOOKS/git.sh"
  assert_git_hook_is_refused "chmod go-w ~/.config/dotyard/hooks/git.sh"
}

@test "a hook in a folder that others can write to doesn't run" {
  create_hook git.sh 'echo "hook ran"'
  chmod 777 "$HOOKS"
  assert_git_hook_is_refused "chmod go-w ~/.config/dotyard/hooks"
}

@test "a hook doesn't run when others can write to the settings folder" {
  create_hook git.sh 'echo "hook ran"'
  chmod 777 "$FAKE_HOME/.config/dotyard"
  assert_git_hook_is_refused "chmod go-w ~/.config/dotyard"
}

@test "the message names every path that others can write to" {
  create_hook git.sh 'echo "hook ran"'
  chmod 775 "$HOOKS/git.sh" "$HOOKS" "$FAKE_HOME/.config/dotyard" "$FAKE_HOME/.config"
  assert_git_hook_is_refused "chmod go-w ~/.config/dotyard/hooks/git.sh ~/.config/dotyard/hooks ~/.config/dotyard ~/.config"
}

@test "dotyard makes a settings folder that the group can't write to" {
  rm -r "$FAKE_HOME/.config/dotyard"
  (umask 002 && dotyard link fd)
  assert_contains "$(ls -ld "$FAKE_HOME/.config/dotyard")" "drwxr-xr-x"
}

@test "a hook doesn't run when its permissions can't be read" {
  # On macOS dotyard uses /bin/ls, which a test can't replace.
  skip_on_macos
  create_hook git.sh 'echo "hook ran"'
  printf '#!/bin/sh\nexit 1\n' >"$FAKE_MACHINE/commands/ls"
  chmod 755 "$FAKE_MACHINE/commands/ls"
  assert_git_hook_is_refused "can't find out who can write to ~/.config/dotyard/hooks/git.sh"
}

# Makes a folder outside the settings folder, with a hook of git in it.
create_hook_elsewhere() {
  mkdir "$FAKE_HOME/my-hooks"
  chmod 755 "$FAKE_HOME/my-hooks"
  # $0 is the path that dotyard ran.
  echo 'echo "hook ran from $0"' >"$FAKE_HOME/my-hooks/git.sh"
  chmod 644 "$FAKE_HOME/my-hooks/git.sh"
}

@test "a hook that is a link runs by its real path" {
  create_hook_elsewhere
  ln -s ../../../my-hooks/git.sh "$HOOKS/git.sh"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "hook ran from $FAKE_HOME/my-hooks/git.sh"
}

@test "Ctrl-C during a hook keeps the list of installed tools" {
  # /proc tells the hook which process is dotyard.
  skip_on_macos
  dotyard link git fd
  local installed_tools_file="$FAKE_HOME/.local/state/dotyard/installed" installed_tools
  installed_tools="$(cat "$installed_tools_file")"
  assert_contains "$installed_tools" "fd"
  # The parent of the hook is a subshell, and the parent of that is dotyard.
  create_hook git.sh 'read -r _ _ _ dotyard_process _ <"/proc/$PPID/stat"' \
    'kill -s INT "$dotyard_process"' 'sleep 1'
  run --separate-stderr dotyard link git
  assert_exit_code 130
  assert_file_text "$installed_tools_file" "$installed_tools"
}

@test "a link to a hook in a folder that others can write to doesn't run" {
  create_hook_elsewhere
  chmod 777 "$FAKE_HOME/my-hooks"
  ln -s "$FAKE_HOME/my-hooks/git.sh" "$HOOKS/git.sh"
  assert_git_hook_is_refused "chmod go-w ~/my-hooks"
}

@test "a hook that is a link to another link doesn't run" {
  create_hook_elsewhere
  ln -s "$FAKE_HOME/my-hooks/git.sh" "$FAKE_HOME/second-link"
  ln -s "$FAKE_HOME/second-link" "$HOOKS/git.sh"
  assert_git_hook_is_refused "it is a link to another link"
}

@test "a hook that belongs to someone else doesn't run" {
  # A file of root, through a link.
  ln -s /etc/profile "$HOOKS/git.sh"
  assert_git_hook_is_refused "the file isn't yours"
}

# ─── Which tools ────────────────────────────────────────────────────────

@test "an installed tool with a hook has to be picked" {
  # git is in the manifest, sh isn't, and both are installed on every machine.
  create_hook git.sh 'echo "hook ran"'
  create_hook sh.sh 'echo "hook ran"'
  dotyard link fd
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$output" "hook ran"
  assert_same_text "fd" "$(tools_in_config tools)"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "hook ran"
  assert_same_text "fd git" "$(tools_in_config tools)"
}

@test "a hook can install a tool that nothing else has" {
  create_hook some-app.sh '# platforms: linux mac' 'mkdir -p "$HOME/.local/bin"' \
    'printf "#!/bin/sh\necho 1.0.0\n" >"$HOME/.local/bin/some-app"' \
    'chmod 755 "$HOME/.local/bin/some-app"' 'echo "some-app: installed"'
  run --separate-stderr dotyard link some-app
  assert_exit_code 0
  assert_contains "$(tools_in_config tools)" "some-app"
  run --separate-stderr dotyard status some-app
  assert_contains "$output" "installed:  $FAKE_HOME/.local/bin/some-app"
  assert_contains "$output" "hook:       ~/.config/dotyard/hooks/some-app.sh"
  run --separate-stderr dotyard doctor some-app
  assert_contains "$output" "some-app: hook ~/.config/dotyard/hooks/some-app.sh"
}

@test "a hook runs only on the platforms in its platforms line" {
  create_hook some-app.sh '# platforms: windows' 'echo "hook ran"'
  run --separate-stderr dotyard link some-app
  assert_exit_code 0
  assert_not_contains "$output" "hook ran"
  assert_contains "$stderr" "some-app: not used on"
}

@test "the message about an unknown tool says that a hook can install it" {
  run --separate-stderr dotyard link some-app
  assert_exit_code 2
  assert_contains "$stderr" "docs/hooks.md"
}

@test "a hook whose name can't be a tool is skipped" {
  create_hook 'my app.sh' 'echo "hook ran"'
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_not_contains "$output" "my app"
  assert_contains "$stderr" "my app can't be the name of a tool"
}

@test "doctor reports a wrong platform name in a hook" {
  create_hook some-app.sh '# platforms: debain' 'echo "hook ran"'
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "its platforms line has an unknown name: debain"
}

@test "add reads the hooks again without counting them double" {
  create_hook git.sh 'echo "hook ran"'
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_not_contains "$stderr" "more than one hook"
}

# ─── The file ───────────────────────────────────────────────────────────

@test "a hook can be in another language" {
  # awk is on every test machine. Its comments start with # too.
  create_hook git.awk '#!/usr/bin/awk -f' '# platforms: all' \
    'BEGIN { print "awk ran for " ENVIRON["DOTYARD_TOOL"] }'
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "awk ran for git"
}

@test "a hook in another language needs permission to run" {
  create_hook git '#!/bin/sh' 'echo "hook ran"'
  chmod 644 "$HOOKS/git"
  assert_git_hook_is_refused "chmod +x ~/.config/dotyard/hooks/git"
}

@test "notes next to a hook don't replace it" {
  create_hook git.sh 'echo "hook ran"'
  echo "what my hook does" >"$HOOKS/git.md"
  chmod 644 "$HOOKS/git.md"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "hook ran"
  assert_contains "$stderr" "skipped ~/.config/dotyard/hooks/git.md, because it isn't executable"
}

# ─── What a hook gets and gives back ────────────────────────────────────

@test "a dry run only starts a hook with a dry-run line, and changes nothing" {
  dotyard link git fd
  # Single quotes: the hooks have to fill these in, not this test.
  create_hook git.sh '# dry-run: yes' \
    'if [[ $1 == --dry-run ]]; then echo "would make a file"; exit 0; fi' \
    'touch "$HOME/made-by-git"'
  # Has the text --dry-run in its code, but not the line.
  create_hook fd.sh 'echo "this ignores --dry-run"' 'touch "$HOME/made-by-fd"'
  local state_before
  state_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run git fd
  assert_exit_code 0
  assert_contains "$output" "would make a file"
  assert_contains "$output" "would run: ~/.config/dotyard/hooks/fd.sh"
  assert_same_text "$state_before" "$(describe_home_and_repo)"
}

@test "a hook gets the flags, and its next: lines go to Next steps" {
  create_hook git.sh 'echo "arguments: $*"' 'echo "next: log in to the app"'
  run --separate-stderr dotyard link git --verbose --force
  assert_exit_code 0
  assert_contains "$output" "arguments: --verbose --force"
  assert_contains "$output" "git: log in to the app"
}

@test "a failing hook fails its tool" {
  create_hook some-app.sh 'exit 3'
  run --separate-stderr dotyard link some-app
  assert_exit_code 1
  assert_contains "$stderr" "hooks/some-app.sh failed (exit 3)"
  assert_not_contains "$(tools_in_config tools)" "some-app"
}
