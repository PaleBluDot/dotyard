#!/usr/bin/env bats
#
# Which hooks dotyard runs, in which order, and when it refuses. The hooks here
# are made up. hooks.bats tests the real ones that ship with dotyard.

load ../fake-machine

setup() {
  create_fake_machine
  # Files that ship with dotyard are next to its program. dotyard looks for
  # manifests/ to find them.
  GENERAL_HOOKS="$FAKE_MACHINE/program/hooks"
  PERSONAL_HOOKS="$FAKE_HOME/.config/dotyard/hooks"
  mkdir -p "$FAKE_MACHINE/program/manifests" "$GENERAL_HOOKS" "$PERSONAL_HOOKS"
  chmod 755 "$FAKE_HOME/.config/dotyard" "$PERSONAL_HOOKS"
}

# Writes a hook that only its owner can change, and that may run.
# Argument 1: its path. The rest: its lines.
create_hook() {
  local hook_path="$1"
  shift
  printf '%s\n' "$@" >"$hook_path"
  chmod 755 "$hook_path"
}

# Turns off dotyard's own git hook.
turn_off_git_hook() {
  printf '[[hooks]]\ngit = off\n' >"$FAKE_HOME/.config/dotyard/dotyard.conf"
}

# Makes a general and a personal hook for git.
create_both_git_hooks() {
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: all' 'echo "general ran"'
  create_hook "$PERSONAL_HOOKS/git.sh" 'echo "personal ran"'
}

# ─── Which ones run ─────────────────────────────────────────────────────

@test "the general hook runs first, then the personal one" {
  create_both_git_hooks
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "general ran
personal ran"
}

@test "a failing general hook stops the personal one" {
  create_both_git_hooks
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: all' 'exit 3'
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "hooks/git.sh failed (exit 3)"
  assert_not_contains "$output" "personal ran"
}

@test "a hook in ../share/dotyard is found" {
  mkdir -p "$FAKE_MACHINE/share"
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: all' 'echo "general ran"'
  mkdir "$FAKE_MACHINE/share/dotyard"
  mv "$GENERAL_HOOKS" "$FAKE_MACHINE/program/manifests" "$FAKE_MACHINE/share/dotyard/"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "general ran"
}

@test "a hook runs only on the platforms in its platforms line" {
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: windows' 'echo "general ran"'
  create_hook "$PERSONAL_HOOKS/git.sh" '# platforms: linux mac' 'echo "personal ran"'
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_not_contains "$output" "general ran"
  assert_contains "$output" "personal ran"
}

@test "a tool that is only a hook is used where its hook runs" {
  create_hook "$GENERAL_HOOKS/some-app.sh" '# platforms: linux mac' 'echo "some-app: installed"'
  create_hook "$GENERAL_HOOKS/other-app.sh" '# platforms: windows' 'echo "other-app: installed"'
  run --separate-stderr dotyard link some-app other-app
  assert_exit_code 0
  assert_contains "$output" "some-app: installed"
  assert_not_contains "$output" "other-app: installed"
  assert_contains "$stderr" "other-app: not used on"
}

@test "hooks of tools that weren't picked don't run" {
  # sh is installed on every machine, so dotyard could think it is in use.
  create_hook "$GENERAL_HOOKS/sh.sh" '# platforms: all' 'echo "sh hook ran"'
  create_hook "$GENERAL_HOOKS/fd.sh" '# platforms: all' 'echo "fd hook ran"'
  dotyard link git
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$output" "hook ran"
  assert_not_contains " $(tools_in_config tools) " " sh "
}

@test "an installed tool with a manifest and a hook has to be picked" {
  # git has a manifest and is installed on every test machine.
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: all' 'echo "general ran"'
  dotyard link fd
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$output" "general ran"
  assert_not_contains " $(tools_in_config tools) " " git "
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "general ran"
  assert_contains " $(tools_in_config tools) " " git "
}

# ─── Turning one off ────────────────────────────────────────────────────

@test "off in dotyard.conf turns off the general hook, not the personal one" {
  create_both_git_hooks
  turn_off_git_hook
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_not_contains "$output" "general ran"
  assert_contains "$output" "personal ran"
}

@test "with a mistake in dotyard.conf no general hook runs" {
  create_both_git_hooks
  printf '[[hooks]]\ngit = no\n' >"$FAKE_HOME/.config/dotyard/dotyard.conf"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "ran"
  assert_contains "$stderr" 'only "off" is possible'
}

@test "status and doctor show the hooks of a tool" {
  create_both_git_hooks
  turn_off_git_hook
  run --separate-stderr dotyard status git
  assert_exit_code 0
  assert_contains "$output" "git.sh (turned off in dotyard.conf)"
  assert_contains "$output" "personal, ~/.config/dotyard/hooks/git.sh"
  run --separate-stderr dotyard status
  assert_contains "$output" "general (off), personal"
  run --separate-stderr dotyard doctor git
  assert_contains "$output" "turned off in dotyard.conf"
  assert_contains "$output" "personal hook ~/.config/dotyard/hooks/git.sh"
}

# ─── Personal hooks ─────────────────────────────────────────────────────

@test "a personal hook can be in another language" {
  # awk is on every test machine. Its comments start with # too.
  create_hook "$PERSONAL_HOOKS/git.awk" '#!/usr/bin/awk -f' '# platforms: all' \
    'BEGIN { print "awk ran for " ENVIRON["DOTYARD_TOOL"] }'
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "awk ran for git"
}

@test "a hook in another language needs permission to run" {
  create_hook "$PERSONAL_HOOKS/git" '#!/bin/sh' 'echo "personal ran"'
  chmod 644 "$PERSONAL_HOOKS/git"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "personal ran"
  assert_contains "$stderr" "chmod +x ~/.config/dotyard/hooks/git"
}

@test "a personal hook that others can write to doesn't run" {
  create_both_git_hooks
  chmod 757 "$PERSONAL_HOOKS/git.sh"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "personal ran"
  assert_contains "$stderr" "others can write to ~/.config/dotyard/hooks/git.sh"
}

@test "a personal hook in a folder that others can write to doesn't run" {
  create_both_git_hooks
  chmod 777 "$PERSONAL_HOOKS"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "personal ran"
  assert_contains "$stderr" "others can write to ~/.config/dotyard/hooks,"
}

@test "a personal hook that its group can write to doesn't run" {
  create_both_git_hooks
  # Also when the group has the user's own name, as in the test images.
  chmod 775 "$PERSONAL_HOOKS/git.sh"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "personal ran"
  assert_contains "$stderr" "chmod go-w ~/.config/dotyard/hooks/git.sh"
}

@test "a personal hook doesn't run when others can write to the settings folder" {
  create_both_git_hooks
  chmod 777 "$FAKE_HOME/.config/dotyard"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_not_contains "$output" "personal ran"
  assert_contains "$stderr" "others can write to ~/.config/dotyard,"
}

@test "notes next to a hook don't replace it" {
  create_both_git_hooks
  echo "what my hook does" >"$PERSONAL_HOOKS/git.md"
  chmod 644 "$PERSONAL_HOOKS/git.md"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "personal ran"
  assert_contains "$stderr" "skipped ~/.config/dotyard/hooks/git.md, because it isn't executable"
}

# ─── What a hook gets and gives back ────────────────────────────────────

@test "a dry run only calls hooks with a dry-run line, and changes nothing" {
  dotyard link git
  # Single quotes: the hooks have to fill these in, not this test.
  create_hook "$GENERAL_HOOKS/git.sh" '# platforms: all' '# dry-run: yes' \
    'if [[ $1 == --dry-run ]]; then echo "would make a file"; exit 0; fi' \
    'touch "$HOME/made-by-general"'
  # Has the text --dry-run in its code, but not the line.
  create_hook "$PERSONAL_HOOKS/git.sh" 'echo "this ignores --dry-run"' \
    'touch "$HOME/made-by-personal"'
  local state_before
  state_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run git
  assert_exit_code 0
  assert_contains "$output" "would make a file"
  assert_contains "$output" "would run: ~/.config/dotyard/hooks/git.sh"
  assert_same_text "$state_before" "$(describe_home_and_repo)"
}

@test "a hook gets the flags, and its next: lines go to Next steps" {
  create_hook "$PERSONAL_HOOKS/git.sh" 'echo "arguments: $*"' 'echo "next: log in to the app"'
  run --separate-stderr dotyard link git --verbose --force
  assert_exit_code 0
  assert_contains "$output" "arguments: --verbose --force"
  assert_contains "$output" "git: log in to the app"
}

@test "a hook can install a tool that no package manager has" {
  create_hook "$GENERAL_HOOKS/some-app.sh" '# platforms: all' \
    'mkdir -p "$HOME/.local/bin"' \
    'printf "#!/bin/sh\necho 1.0.0\n" >"$HOME/.local/bin/some-app"' \
    'chmod 755 "$HOME/.local/bin/some-app"' 'echo "some-app: installed"'
  run --separate-stderr dotyard link some-app
  assert_exit_code 0
  assert_contains "$(tools_in_config tools)" "some-app"
  run --separate-stderr dotyard status some-app
  assert_contains "$output" "installed:  $FAKE_HOME/.local/bin/some-app"
}
