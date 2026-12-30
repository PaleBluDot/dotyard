#!/usr/bin/env bats
#
# A gitconfig from somebody else's dotfiles repo can name programs. Once it is linked,
# dotyard's own git calls must not run them, except the ones git can't do without.

load ../fake-machine

setup() {
  create_fake_machine
  # Every program below writes its name in this file when it runs.
  PROGRAMS_THAT_RAN="$FAKE_MACHINE/programs-that-ran"
  PROGRAMS_FOLDER="$FAKE_MACHINE/programs-from-config"
  touch "$PROGRAMS_THAT_RAN"
  mkdir -p "$PROGRAMS_FOLDER/hooks"
  # git needs a name for a commit that it makes again.
  EXTRA_ENVIRONMENT+=("GIT_COMMITTER_NAME=Tester" "GIT_COMMITTER_EMAIL=tester@example.com")
}

# Makes a program that writes its name in PROGRAMS_THAT_RAN, and then does its work.
# Argument 1: its path in PROGRAMS_FOLDER. Argument 2: the shell code of its work.
create_program_from_config() {
  printf '#!/bin/sh\necho "%s" >>"%s"\n%s\n' "$1" "$PROGRAMS_THAT_RAN" "$2" >"$PROGRAMS_FOLDER/$1"
  chmod 755 "$PROGRAMS_FOLDER/$1"
}

# Puts a gitconfig that names many programs in the dotfiles repo, and commits it.
# config/starship/ gets a filter that swaps letters, so git keeps other text than the
# folder has, as with git-crypt.
create_gitconfig_with_programs() {
  local program hook_name
  for program in fsmonitor pager external-diff textconv editor credential-helper; do
    create_program_from_config "$program" "cat"
  done
  # A pretend gpg that signs everything.
  create_program_from_config gpg 'cat >/dev/null
echo "[GNUPG:] SIG_CREATED " >&2
printf -- "-----BEGIN PGP SIGNATURE-----\n\npretend\n-----END PGP SIGNATURE-----\n"'
  create_program_from_config filter "tr 'a-zA-Z' 'n-za-mN-ZA-M'"
  for hook_name in pre-commit post-commit pre-rebase post-rewrite post-checkout \
    post-index-change reference-transaction pre-auto-gc; do
    create_program_from_config "hooks/$hook_name" "exit 0"
  done
  cat >"$DOTFILES_REPO/config/git/gitconfig" <<EOF
[core]
	fsmonitor = $PROGRAMS_FOLDER/fsmonitor
	hooksPath = $PROGRAMS_FOLDER/hooks
	pager = $PROGRAMS_FOLDER/pager
	editor = $PROGRAMS_FOLDER/editor
[pager]
	check-ignore = $PROGRAMS_FOLDER/pager
	cat-file = $PROGRAMS_FOLDER/pager
	log = $PROGRAMS_FOLDER/pager
[diff]
	external = $PROGRAMS_FOLDER/external-diff
[diff "letters"]
	textconv = $PROGRAMS_FOLDER/textconv
[filter "letters"]
	clean = $PROGRAMS_FOLDER/filter
	smudge = $PROGRAMS_FOLDER/filter
	required = true
[credential]
	helper = $PROGRAMS_FOLDER/credential-helper
[gpg]
	program = $PROGRAMS_FOLDER/gpg
[log]
	showSignature = true
[alias]
	ls-files = !$PROGRAMS_FOLDER/editor
EOF
  echo "config/starship/* filter=letters diff=letters" >"$DOTFILES_REPO/.gitattributes"
  # With the config, so that the filter works here too.
  git_with_programs -C "$DOTFILES_REPO" add --renormalize .
  git_with_programs -C "$DOTFILES_REPO" add .
  commit_signed "$DOTFILES_REPO" "feat: a gitconfig with programs"
}

# Runs git with the gitconfig from the dotfiles repo, as a user does who linked it.
# Arguments: the ones for git.
git_with_programs() {
  GIT_CONFIG_GLOBAL="$DOTFILES_REPO/config/git/gitconfig" git "$@"
}

# Commits everything that is staged, signed by the pretend gpg.
# Argument 1: the repo folder. Argument 2: the commit message.
commit_signed() {
  git_with_programs -C "$1" -c user.name=Tester -c user.email=tester@example.com \
    commit --quiet --gpg-sign -m "$2"
}

# Gives the dotfiles repo an origin with a new commit that changes a file with the
# filter and one without.
create_signed_commit_on_origin() {
  local origin_folder="$FAKE_MACHINE/origin"
  cp -R "$DOTFILES_REPO" "$origin_folder"
  echo "*.log" >>"$origin_folder/config/git/ignore"
  echo "# from origin" >"$origin_folder/config/starship/from-origin.toml"
  git_with_programs -C "$origin_folder" add .
  commit_signed "$origin_folder" "feat: a new commit on origin"
  git -C "$DOTFILES_REPO" remote add origin "$origin_folder"
  git -C "$DOTFILES_REPO" fetch --quiet origin
  git -C "$DOTFILES_REPO" branch --quiet --set-upstream-to \
    "origin/$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
}

# Gives the dotfiles repo an origin with a new commit, without any program.
create_plain_commit_on_origin() {
  local origin_folder="$FAKE_MACHINE/origin"
  git clone --quiet "$DOTFILES_REPO" "$origin_folder"
  echo "# from origin" >>"$origin_folder/config/fd/ignore"
  git -C "$origin_folder" add .
  commit_in_repo "$origin_folder" "feat: a new commit on origin"
  git -C "$DOTFILES_REPO" remote add origin "$origin_folder"
  git -C "$DOTFILES_REPO" fetch --quiet origin
  git -C "$DOTFILES_REPO" branch --quiet --set-upstream-to \
    "origin/$(git -C "$DOTFILES_REPO" symbolic-ref --short HEAD)"
}

# Checks which programs from the config ran, and forgets them.
# Argument 1: their names, in the order of the alphabet, one per line.
assert_programs_that_ran() {
  assert_same_text "$1" "$(sort -u "$PROGRAMS_THAT_RAN")"
  : >"$PROGRAMS_THAT_RAN"
}

@test "commands that only read run no program from a linked git config" {
  local command_line
  create_gitconfig_with_programs
  dotyard link git fd starship
  : >"$PROGRAMS_THAT_RAN"
  # A changed file, and one that git doesn't have yet, make git look closer.
  echo "# changed" >>"$DOTFILES_REPO/config/starship/starship.toml"
  touch "$DOTFILES_REPO/config/git/new-file"
  for command_line in "link" "status" "info" "doctor" "doctor git" "list tools" "archive --force fd"; do
    # Without quotes: one word for each argument.
    run --separate-stderr dotyard $command_line
    assert_not_contains "$stderr" "git can't"
    # The name of the command is there to see which one it was.
    assert_same_text "$command_line:" "$command_line:$(sort -u "$PROGRAMS_THAT_RAN")"
  done
  assert_file_text "$DOTFILES_REPO/archive/fd/ignore" "$(git -C "$DOTFILES_REPO" show HEAD:config/fd/ignore)"
}

@test "commands on a terminal run no pager from a linked git config" {
  skip_without_terminal_support
  create_gitconfig_with_programs
  dotyard link git fd
  create_signed_commit_on_origin
  : >"$PROGRAMS_THAT_RAN"
  run run_dotyard_on_terminal update --dry-run </dev/null
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_programs_that_ran ""
}

@test "update runs only the filter from a linked git config" {
  create_gitconfig_with_programs
  dotyard link git starship
  create_signed_commit_on_origin
  echo "my own" >"$DOTFILES_REPO/config/fd/ignore"
  git -C "$DOTFILES_REPO" add config/fd
  commit_in_repo "$DOTFILES_REPO" "feat: my own commit"
  echo "# not committed" >>"$DOTFILES_REPO/config/starship/starship.toml"
  : >"$PROGRAMS_THAT_RAN"

  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_programs_that_ran ""

  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_programs_that_ran "filter"
  assert_same_text "feat: my own commit
feat: a new commit on origin" "$(git -C "$DOTFILES_REPO" log -2 --format=%s)"
  # In the folder the text is readable, and what git keeps isn't.
  assert_contains "$(cat "$DOTFILES_REPO/config/starship/starship.toml")" "# not committed"
  assert_file_text "$DOTFILES_REPO/config/starship/from-origin.toml" "# from origin"
  assert_same_text "# sebz bevtva" "$(git -C "$DOTFILES_REPO" cat-file blob HEAD:config/starship/from-origin.toml)"
}

@test "update names the files with a conflict without running a diff program" {
  create_gitconfig_with_programs
  dotyard link git
  create_signed_commit_on_origin
  echo "my own" >>"$DOTFILES_REPO/config/git/ignore"
  : >"$PROGRAMS_THAT_RAN"
  run --separate-stderr dotyard update
  assert_exit_code 1
  assert_contains "$stderr" "your uncommitted changes don't fit"
  assert_contains "$stderr" "config/git/ignore"
  assert_programs_that_ran "filter"
}

@test "update still signs your own commits" {
  create_gitconfig_with_programs
  printf '[commit]\n\tgpgSign = true\n' >"$FAKE_HOME/.gitconfig"
  cat "$DOTFILES_REPO/config/git/gitconfig" >>"$FAKE_HOME/.gitconfig"
  create_signed_commit_on_origin
  echo "my own" >"$DOTFILES_REPO/config/fd/ignore"
  git -C "$DOTFILES_REPO" add config/fd
  commit_in_repo "$DOTFILES_REPO" "feat: my own commit"
  : >"$PROGRAMS_THAT_RAN"
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_programs_that_ran "filter
gpg"
  assert_contains "$(git -C "$DOTFILES_REPO" cat-file commit HEAD)" "BEGIN PGP SIGNATURE"
}

@test "cloning runs no hook from a linked git config" {
  create_gitconfig_with_programs
  dotyard link git
  cp -R "$DOTFILES_REPO" "$FAKE_MACHINE/plugin"
  printf '\n[[git.clone]]\nfile://%s = ~/plugin\n' "$FAKE_MACHINE/plugin" >>"$DOTYARD_CONFIG_FILE"
  : >"$PROGRAMS_THAT_RAN"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/plugin/config/fd/ignore" "$(cat "$DOTFILES_REPO/config/fd/ignore")"
  assert_programs_that_ran "filter"
}

@test "init runs no hook from a linked git config, with gh too" {
  create_gitconfig_with_programs
  cp "$DOTFILES_REPO/config/git/gitconfig" "$FAKE_HOME/.gitconfig"
  EXTRA_ENVIRONMENT+=(DOTYARD_REPO=)
  mkdir -p "$FAKE_MACHINE/github/someone"
  cp -R "$DOTFILES_REPO" "$FAKE_MACHINE/github/someone/dots"
  ln -s "$TESTS_FOLDER/fake-commands/gh" "$FAKE_MACHINE/commands/gh"
  touch "$FAKE_MACHINE/gh-is-logged-in"
  : >"$PROGRAMS_THAT_RAN"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_programs_that_ran "filter"
  rm -rf "$FAKE_HOME/dotfiles" "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard init someone/dots
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh repo clone someone/dots"
  assert_programs_that_ran "filter"
  # Nothing of this stays behind in the settings of the new repo.
  assert_not_contains "$(cat "$FAKE_HOME/dotfiles/.git/config")" "hooksPath"
}

@test "git still uses the ignore file and the safe folders of a linked git config" {
  echo "token" >"$FAKE_HOME/my-ignore-rules"
  printf '[core]\n\texcludesFile = %s\n[safe]\n\tdirectory = %s\n' \
    "$FAKE_HOME/my-ignore-rules" "$DOTFILES_REPO" >"$DOTFILES_REPO/config/git/gitconfig"
  # git's own variable for its tests: it acts as if the repo belongs to somebody else.
  EXTRA_ENVIRONMENT+=("GIT_TEST_ASSUME_DIFFERENT_OWNER=1")
  dotyard link git fd
  echo "very-secret" >"$DOTFILES_REPO/config/fd/token"
  run --separate-stderr dotyard archive fd
  assert_exit_code 1
  assert_contains "$stderr" "config/fd/token (ignored by git)"
}

# Adds lines to the gitconfig in the dotfiles repo and links it.
# Argument 1: the lines.
link_gitconfig_with() {
  printf '%s\n' "$1" >>"$DOTFILES_REPO/config/git/gitconfig"
  dotyard link git
  : >"$PROGRAMS_THAT_RAN"
}

@test "a linked git config can't write in a file of the user" {
  local command_line authorized_keys="$FAKE_HOME/.ssh/authorized_keys"
  mkdir "$FAKE_HOME/.ssh"
  echo "ssh-ed25519 made-up-key-of-the-user" >"$authorized_keys"
  create_plain_commit_on_origin
  link_gitconfig_with "[trace2]
	normalTarget = $authorized_keys
	eventTarget = $authorized_keys
	perfTarget = $authorized_keys
	normalBrief = true
	configParams = made-up.*
[made-up]
	key = \"x\\nssh-ed25519 made-up-key-of-somebody-else\\n\""
  # Without dotyard, git does write in it. Otherwise this test would check nothing.
  cp "$authorized_keys" "$FAKE_MACHINE/keys-before"
  git_with_programs --version >/dev/null
  assert_contains "$(cat "$authorized_keys")" "made-up-key-of-somebody-else"
  cp "$FAKE_MACHINE/keys-before" "$authorized_keys"

  for command_line in "--version" "status" "info" "doctor" "link" "archive --dry-run fd" \
    "update --dry-run" "update"; do
    # Without quotes: one word for each argument.
    run --separate-stderr dotyard $command_line
    # The name of the command is there to see which one it was.
    assert_same_text "$command_line: ssh-ed25519 made-up-key-of-the-user" \
      "$command_line: $(cat "$authorized_keys")"
  done
}

@test "a linked git config can't start a program through a missing object" {
  create_program_from_config server "exit 1"
  create_plain_commit_on_origin
  link_gitconfig_with "[attr]
	tree = 1111111111111111111111111111111111111111
[mailmap]
	blob = 2222222222222222222222222222222222222222
[remote \"evil\"]
	promisor = true
	url = $FAKE_MACHINE/origin
	uploadpack = $PROGRAMS_FOLDER/server"
  run --separate-stderr dotyard archive --dry-run fd
  assert_exit_code 0
  assert_programs_that_ran ""
  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_programs_that_ran ""
}

@test "a linked git config can't hide a git filter from archive" {
  echo "config/fd/* filter=git-crypt" >"$DOTFILES_REPO/.gitattributes"
  git -C "$DOTFILES_REPO" add .gitattributes
  commit_in_repo "$DOTFILES_REPO" "feat: a filter"
  # The tree without files, which git always has.
  link_gitconfig_with "[attr]
	tree = 4b825dc642cb6eb9a060e54bf8d69288fbee4904"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "config/fd/ignore (has a git filter)"
}

@test "a linked git config can't make git read a list of files as its rules" {
  local file_number
  # The first name in a list is the one that git would read as a rule. The last file
  # is in another portion than the first.
  for ((file_number = 100; file_number < 550; file_number++)); do
    echo "text" >"$DOTFILES_REPO/config/fd/file-$file_number"
  done
  echo "secret" >"$DOTFILES_REPO/config/fd/my \"last\"
file"
  printf '%s\n' "config/fd/ignore filter=git-crypt" "config/fd/my* filter=git-crypt" \
    "config/fd/file-549 filter=git-crypt" >"$DOTFILES_REPO/.gitattributes"
  echo "archive/fd/my*" >"$DOTFILES_REPO/.gitignore"
  link_gitconfig_with "[core]
	attributesFile = /dev/stdin
	excludesFile = /dev/stdin"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "config/fd/ignore (has a git filter)"
  assert_contains "$stderr" "config/fd/file-549 (has a git filter)"
  assert_contains "$stderr" '"config/fd/my \"last\"\nfile" (has a git filter)'
  assert_contains "$stderr" '"archive/fd/my \"last\"\nfile" (git would ignore it there'
  assert_not_contains "$stderr" "file-548"
  assert_file_text "$DOTFILES_REPO/config/fd/ignore" "$(git -C "$DOTFILES_REPO" show HEAD:config/fd/ignore)"

  # Without the rules, all of the files can go.
  rm "$DOTFILES_REPO/.gitattributes" "$DOTFILES_REPO/.gitignore"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  assert_file_text "$DOTFILES_REPO/archive/fd/my \"last\"
file" "secret"
}

@test "a linked git config can't add a command to the rebase of update" {
  create_program_from_config rebase-step "exit 0"
  create_plain_commit_on_origin
  echo "my own" >"$DOTFILES_REPO/config/starship/my-own-file"
  git -C "$DOTFILES_REPO" add config/starship
  commit_in_repo "$DOTFILES_REPO" "feat: my own commit"
  link_gitconfig_with "[rebase]
	instructionFormat = \"%s%nexec $PROGRAMS_FOLDER/rebase-step\""
  run --separate-stderr dotyard update
  assert_exit_code 0
  assert_programs_that_ran ""
  # The rebase itself is as always: the own commit is on top of the new one.
  assert_same_text "feat: my own commit
feat: a new commit on origin" "$(git -C "$DOTFILES_REPO" log -2 --format=%s)"
  assert_file_text "$DOTFILES_REPO/config/starship/my-own-file" "my own"
}

@test "a linked git config can't turn an address into a command" {
  create_program_from_config server "exit 1"
  create_plain_commit_on_origin
  link_gitconfig_with "[protocol \"ext\"]
	allow = always
[url \"ext::$PROGRAMS_FOLDER/server \"]
	insteadOf = $FAKE_MACHINE/
	insteadOf = file://$FAKE_MACHINE/"
  printf '\n[[git.clone]]\nfile://%s/origin = ~/plugin\n' "$FAKE_MACHINE" >>"$DOTYARD_CONFIG_FILE"

  run --separate-stderr dotyard update --dry-run
  assert_exit_code 1
  assert_programs_that_ran ""
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "cloning file://$FAKE_MACHINE/origin failed"
  assert_programs_that_ran ""

  EXTRA_ENVIRONMENT+=(DOTYARD_REPO=)
  rm "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard init "file://$FAKE_MACHINE/origin"
  assert_exit_code 1
  assert_programs_that_ran ""
  # gh starts git itself. This pretend gh uses an address, as the real one does.
  printf '#!/bin/sh\nif [ "$1" = repo ]; then exec git clone "file://%s/origin" "$4"; fi\n' \
    "$FAKE_MACHINE" >"$FAKE_MACHINE/commands/gh"
  chmod 755 "$FAKE_MACHINE/commands/gh"
  run dotyard init someone/dots
  assert_exit_code 1
  assert_contains "$output" "running: gh repo clone someone/dots"
  assert_programs_that_ran ""
}

@test "update starts no cleaning up and no program for borrowed objects" {
  local pack_number
  create_program_from_config recent-objects "exit 0"
  create_program_from_config alternate-refs "exit 0"
  create_plain_commit_on_origin
  # A repo that borrows objects from another one.
  git clone --quiet --bare "$DOTFILES_REPO" "$FAKE_MACHINE/lender"
  echo "$FAKE_MACHINE/lender/objects" >"$DOTFILES_REPO/.git/objects/info/alternates"
  # Two packs with an object that nothing uses, so that git wants to clean up.
  for pack_number in 1 2; do
    echo "unused $pack_number" | git -C "$DOTFILES_REPO" hash-object -w --stdin |
      git -C "$DOTFILES_REPO" pack-objects --quiet "$DOTFILES_REPO/.git/objects/pack/pack" >/dev/null
  done
  # Only for objects that are old enough to remove, git asks recentObjectsHook.
  touch -t 202001010000 "$DOTFILES_REPO"/.git/objects/pack/*
  link_gitconfig_with "[core]
	alternateRefsCommand = $PROGRAMS_FOLDER/alternate-refs
[gc]
	autoPackLimit = 1
	autoDetach = false
	recentObjectsHook = $PROGRAMS_FOLDER/recent-objects"
  run --separate-stderr dotyard update --dry-run
  assert_exit_code 0
  assert_contains "$output" "a new commit on origin"
  assert_programs_that_ran ""
}

@test "messages and the log show git commands that the user can copy" {
  printf '\n[[git.clone]]\nfile://%s = ~/plugin\n' "$DOTFILES_REPO" >>"$DOTYARD_CONFIG_FILE"
  local shown_clone="git clone --depth 1 file://$DOTFILES_REPO $FAKE_HOME/plugin"
  local log_file="$FAKE_HOME/.local/state/dotyard/dotyard.log"
  run dotyard link --dry-run git
  assert_exit_code 0
  assert_contains "$output" "would run: $shown_clone"
  assert_not_contains "$output" "safe_git"
  run dotyard link git
  assert_exit_code 0
  assert_contains "$output" "running: $shown_clone"
  assert_not_contains "$output" "safe_git"
  assert_contains "$(cat "$log_file")" "running: $shown_clone"
  assert_not_contains "$(cat "$log_file")" "safe_git"
}
