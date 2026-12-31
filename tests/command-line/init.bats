#!/usr/bin/env bats
#
# dotyard init: cloning a dotfiles repo, making a new one, and using one that is
# there. The test dotfiles repo is what gets cloned, from its folder.

load ../fake-machine

setup() {
  create_fake_machine
  # A machine that has no dotfiles repo yet.
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  # git needs a name for the first commit of a new repo.
  printf '[user]\n  name = Tester\n  email = tester@example.com\n' >"$FAKE_HOME/.gitconfig"
}

# Checks the place of the repo that dotyard remembers.
# Argument 1: the place, as it is written in dotyard.conf.
assert_remembered_repo() {
  run --separate-stderr dotyard config get repo
  assert_exit_code 0
  assert_same_text "$1" "$output"
}

@test "init clones a repo, remembers it, and the other commands use it" {
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "run: dotyard setup"
  assert_same_text "$(git -C "$DOTFILES_REPO" rev-parse HEAD)" "$(git -C "$FAKE_HOME/dotfiles" rev-parse HEAD)"
  assert_remembered_repo "~/dotfiles"
  run --separate-stderr dotyard list tools
  assert_exit_code 0
  assert_contains "$output" "starship"
}

@test "init clones into the folder after --path" {
  run --separate-stderr dotyard init "$DOTFILES_REPO" --path "$FAKE_HOME/code/my dotfiles"
  assert_exit_code 0
  assert_remembered_repo "~/code/my dotfiles"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard list tools
  assert_contains "$output" "starship"
}

@test "init uses the login of gh for owner/repo" {
  mkdir -p "$FAKE_MACHINE/github/someone"
  cp -R "$DOTFILES_REPO" "$FAKE_MACHINE/github/someone/dots"
  ln -s "$TESTS_FOLDER/fake-commands/gh" "$FAKE_MACHINE/commands/gh"
  touch "$FAKE_MACHINE/gh-is-logged-in"
  run --separate-stderr dotyard init someone/dots
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "gh repo clone someone/dots"
  assert_remembered_repo "~/dotfiles"
}

@test "init starts the setup screen when there is a terminal" {
  skip_without_terminal_support
  # The repo has its own, and setup would ask about replacing this one.
  rm "$FAKE_HOME/.gitconfig"
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "starship"
  assert_remembered_repo "~/dotfiles"
}

@test "init again skips the clone and starts the setup screen" {
  skip_without_terminal_support
  dotyard init "$DOTFILES_REPO"
  # q = leave.
  run dotyard_with_answer q init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "it is cloned already"
  assert_contains "$output" "1) [ ] fd"
  # Another repo never takes its place.
  run --separate-stderr dotyard init someone/other-dots
  assert_exit_code 1
  assert_contains "$stderr" "nothing changed"
}

@test "leaving setup after init keeps the repo and says how to go on" {
  skip_without_terminal_support
  local how_to_go_on="Your dotfiles repo stays in ~/dotfiles. To go on later: dotyard setup"
  run dotyard_with_ctrl_c "" "3) [ ] starship" init "$DOTFILES_REPO"
  assert_exit_code 130
  assert_contains "$output" "$how_to_go_on"
  assert_remembered_repo "~/dotfiles"
  run dotyard_with_answer q init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "$how_to_go_on"
}

@test "init without an address makes a new repo with one commit" {
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_contains "$output" "dotyard add"
  assert_same_text "config/.gitkeep" "$(git -C "$FAKE_HOME/dotfiles" ls-tree -r --name-only HEAD)"
  assert_same_text "1" "$(git -C "$FAKE_HOME/dotfiles" rev-list --count HEAD)"
  assert_same_text "" "$(git -C "$FAKE_HOME/dotfiles" status --porcelain)"
  assert_same_text "" "$(git -C "$FAKE_HOME/dotfiles" remote)"
  assert_remembered_repo "~/dotfiles"
}

@test "add, link, status and setup work in a repo that init made" {
  dotyard init
  run --separate-stderr dotyard status
  assert_exit_code 0
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_same_text "$FAKE_HOME/dotfiles/config/bat" "$(readlink "$FAKE_HOME/.config/bat")"
  assert_file_text "$FAKE_HOME/dotfiles/config/bat/config" "--style=plain"
  # link puts a link back that is gone.
  rm "$FAKE_HOME/.config/bat"
  run --separate-stderr dotyard link bat
  assert_exit_code 0
  assert_same_text "$FAKE_HOME/dotfiles/config/bat" "$(readlink "$FAKE_HOME/.config/bat")"
  run --separate-stderr dotyard status
  assert_exit_code 0
  assert_contains "$output" "bat"
  assert_remembered_repo "~/dotfiles"
}

@test "setup works in a repo that init made" {
  skip_without_terminal_support
  dotyard init
  # The tools that dotyard has a manifest for. q = leave.
  run dotyard_with_answer q setup
  assert_exit_code 0
  assert_contains "$output" "tmux"
  # Files without a program of their own aren't offered.
  assert_not_contains "$output" "chromium-flags"
  mkdir "$FAKE_HOME/.config/bat"
  dotyard add bat
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' setup
  assert_exit_code 0
  assert_contains "$output" "bat"
}

@test "init asks which repo to use and where, and goes on after a wrong address" {
  skip_without_terminal_support
  # A wrong address, the right one, the folder, and q on the list of tools.
  run dotyard_with_answer $'https://me:secret-word@example.com/dots\n'"$DOTFILES_REPO"$'\n~/code/dots\nq' init
  assert_exit_code 0
  assert_contains "$output" "leave the name and password out of the address"
  assert_contains "$output" "starship"
  assert_remembered_repo "~/code/dots"
  assert_not_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-word"
}

@test "leaving the question about the repo changes nothing" {
  skip_without_terminal_support
  local home_before
  home_before="$(describe_home_and_repo)"
  run dotyard_with_answer q init
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed"
  assert_same_text "$home_before" "$(describe_home_and_repo)"
}

@test "on a new computer init asks for the name and email, and commits with them" {
  skip_without_terminal_support
  rm "$FAKE_HOME/.gitconfig"
  # A new repo, in the suggested folder, and an Enter for the tools, the required ones and the shell.
  # Then the name, a wrong email, a right one, and yes.
  run dotyard_with_answer $'\n\n\n\n\nNew Person\nwrong\nnew@example.com\ny' init
  assert_exit_code 0
  assert_contains "$output" "that isn't an email address"
  assert_same_text "New Person" "$(git -C / config --file "$FAKE_HOME/.gitconfig" user.name)"
  assert_same_text "New Person <new@example.com>" "$(git -C "$FAKE_HOME/Projects/dotfiles" log --format='%an <%ae>')"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  # The next time git knows them.
  run dotyard_with_answer $'\n\n\n' setup
  assert_not_contains "$output" "Your name for git"
}

@test "the name and email never go in the dotfiles repo, also not through a link" {
  skip_without_terminal_support
  rm "$FAKE_HOME/.gitconfig"
  printf '[init]\n  defaultBranch = main\n' >"$DOTFILES_REPO/config/git/gitconfig"
  git -C "$DOTFILES_REPO" add --all
  commit_in_repo "$DOTFILES_REPO" "test: no name in the gitconfig"
  # The tools, the required ones and the shell, the name and email, and yes.
  run dotyard_with_answer $'\n\n\nNew Person\nnew@example.com\ny' init --path "$DOTFILES_REPO"
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_repo_unchanged
  assert_same_text "new@example.com" "$(git -C / config --file "$FAKE_HOME/.config/git/config" user.email)"
}

@test "without a name and email, setup says how to make the first commit" {
  skip_without_terminal_support
  rm "$FAKE_HOME/.gitconfig"
  run dotyard_with_answer $'\n\nq' init
  assert_exit_code 0
  assert_contains "$output" "git config --global user.name"
  assert_contains "$output" "commit -m"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
}

@test "init still makes the repo when git has no name to commit with" {
  printf '[user]\n  useConfigOnly = true\n' >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_contains "$stderr" "first commit"
  assert_remembered_repo "~/dotfiles"
}

@test "init --path uses a repo that is there and changes nothing in it" {
  local files_before
  files_before="$(find "$DOTFILES_REPO" ! -path "*/.git/*")"
  run --separate-stderr dotyard init --path "$DOTFILES_REPO/"
  assert_exit_code 0
  assert_remembered_repo "$DOTFILES_REPO"
  assert_same_text "$files_before" "$(find "$DOTFILES_REPO" ! -path "*/.git/*")"
  assert_repo_unchanged
}

@test "init never changes a folder that is already there" {
  mkdir "$FAKE_HOME/dotfiles"
  echo "mine" >"$FAKE_HOME/dotfiles/notes"
  local home_before arguments
  home_before="$(describe_home_and_repo)"
  for arguments in "" "$DOTFILES_REPO" "--force" "$DOTFILES_REPO --force" "--path $FAKE_HOME/dotfiles"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard init $arguments
    assert_exit_code 1
    assert_contains "$stderr" "nothing changed"
    # That command would refuse the folder too.
    assert_not_contains "$stderr" "Use it with"
    assert_same_text "$home_before" "$(describe_home_and_repo)"
  done
}

# Puts a pretend git on the fake machine. Cloning with it runs the given code, and
# everything else goes to the real git. In the code, $dotyard_process is dotyard and the
# last argument is the folder to clone into.
# Argument 1: the code.
make_pretend_git_clone() {
  cat >"$FAKE_MACHINE/commands/git" <<EOF
#!/bin/bash
if [[ " \$* " == *" clone "* ]]; then
  # The parent is the subshell that runs safe_git, and the parent of that is dotyard.
  # The ps of Alpine can't look up one process, but Linux has it in /proc too.
  dotyard_process="\$({ ps -o ppid= -p "\$PPID" 2>/dev/null || cut -d ' ' -f 4 "/proc/\$PPID/stat"; } | tr -d ' ')"
  $1
fi
exec "$(command -v git)" "\$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/git"
}

@test "Ctrl-C while cloning removes the new empty folder, and init works again" {
  make_pretend_git_clone 'kill -s INT "$dotyard_process"; exit 128'
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 130
  assert_contains "$stderr" "stopped by Ctrl-C"
  # A command that the user can copy, not dotyard's own safe_git.
  assert_contains "$stderr" "the last command was stopped: git clone -- $DOTFILES_REPO"
  assert_nothing_at "$FAKE_HOME/dotfiles"

  # An empty folder that was there before stays.
  mkdir -m 755 "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 130
  assert_same_text "" "$(ls -A "$FAKE_HOME/dotfiles")"

  rm "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_remembered_repo "~/dotfiles"
}

@test "Ctrl-C while cloning never removes a folder with something in it" {
  make_pretend_git_clone 'echo "half" >"${@: -1}/file"; kill -s INT "$dotyard_process"; exit 128'
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 130
  assert_file_text "$FAKE_HOME/dotfiles/file" "half"
}

@test "init never goes on with a clone that was stopped while git wrote the files" {
  local arguments
  # Without a checkout there are all commits but no index, and here also a part of the files.
  make_pretend_git_clone "'$(command -v git)' clone --quiet --no-checkout \"\${@: -2:1}\" \"\${@: -1}\"
  mkdir -p \"\${@: -1}/config/git\"; kill -s INT \"\$dotyard_process\"; exit 128"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 130
  rm "$FAKE_MACHINE/commands/git"
  for arguments in "$DOTFILES_REPO" "" "--path $FAKE_HOME/dotfiles"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard init $arguments
    assert_exit_code 1
    assert_contains "$stderr" "the repo in ~/dotfiles is incomplete: cloning it was stopped halfway"
    assert_not_contains "$output" "run: dotyard setup"
    assert_nothing_at "$DOTYARD_CONFIG_FILE"
  done
  # dotyard never deletes it. After that, init works again.
  rm -r "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
}

@test "init uses a new repo without a commit" {
  git init --quiet --template= "$FAKE_HOME/dotfiles"
  mkdir "$FAKE_HOME/dotfiles/config"
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_remembered_repo "~/dotfiles"
}

@test "nobody else can write in what dotyard makes, and a stricter umask stays" {
  rm -r "$FAKE_HOME"
  mkdir "$FAKE_HOME"
  (umask 000 && dotyard init "$DOTFILES_REPO" && dotyard link starship)
  assert_same_text "" "$(find "$FAKE_HOME" -mindepth 1 ! -type l \( -perm -020 -o -perm -002 \))"
  # Others can still read it, as with the umask that most systems have.
  assert_contains "$(find "$FAKE_HOME/dotfiles/config/git/ignore" -perm -044)" "ignore"

  rm -rf "$FAKE_HOME"
  mkdir "$FAKE_HOME"
  (umask 077 && dotyard init "$DOTFILES_REPO")
  # Not .git: git clones a folder on the same disk with hard links to its files.
  assert_same_text "" "$(find "$FAKE_HOME/dotfiles/config" -perm -040)$(find "$FAKE_HOME/dotfiles/config" -perm -004)"
}

@test "the output of a command is shown without a login or token, and its failure counts" {
  make_pretend_git_clone 'echo "from https://me:secret-word@example.com/dots?token=secret-word now"; exit 3'
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$output" "from https://example.com/dots now"
  assert_contains "$stderr" "couldn't clone"
  assert_not_contains "$output$stderr" "secret-word"
}

@test "progress that a command writes over itself is shown as on a terminal" {
  make_pretend_git_clone 'printf "Reading ... 5%%\rReading ... 100%%\r\nnext line\r\n"; exit 3'
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_contains "$output" $'\nReading ... 100%\nnext line'
  assert_not_contains "$output" "5%"
  # The log has everything.
  assert_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "  > Reading ... 5%Reading ... 100%"
}

@test "init uses an empty folder that is already there" {
  mkdir -m 755 "$FAKE_HOME/dotfiles" "$FAKE_HOME/empty"
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_same_text "config/.gitkeep" "$(git -C "$FAKE_HOME/dotfiles" ls-tree -r --name-only HEAD)"
  run --separate-stderr dotyard init "$DOTFILES_REPO" --path "$FAKE_HOME/empty"
  assert_exit_code 0
  assert_remembered_repo "~/empty"
}

@test "init refuses an empty folder that others can write in" {
  local permissions address
  mkdir "$FAKE_HOME/dotfiles"
  for permissions in 777 775 757; do
    chmod "$permissions" "$FAKE_HOME/dotfiles"
    for address in "" "$DOTFILES_REPO"; do
      # shellcheck disable=SC2086  # no argument at all for the empty one
      run --separate-stderr dotyard init $address
      assert_exit_code 1
      assert_contains "$stderr" "others can write in it. Make it only yours: chmod go-w ~/dotfiles"
      assert_same_text "" "$(ls -A "$FAKE_HOME/dotfiles")"
      assert_nothing_at "$DOTYARD_CONFIG_FILE"
    done
  done
}

@test "init refuses an empty folder of another user" {
  # An empty folder of root on Linux.
  if [[ ! -d /mnt || -O /mnt || -n $(ls -A /mnt) ]]; then
    skip "there is no empty folder of another user here"
  fi
  run --separate-stderr dotyard init --path /mnt
  assert_exit_code 1
  assert_contains "$stderr" "can't use the empty folder /mnt, nothing changed: it belongs to someone else"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init doesn't write through a broken link" {
  ln -s "$FAKE_HOME/somewhere" "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard init
  assert_exit_code 1
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_nothing_at "$FAKE_HOME/somewhere"
}

@test "a second init doesn't switch to another repo by itself" {
  dotyard init --path "$DOTFILES_REPO"
  # Without an address it goes on with the repo that dotyard knows.
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_contains "$output" "using the dotfiles repo in"
  run --separate-stderr dotyard init someone/other-dots
  assert_exit_code 1
  assert_contains "$stderr" "--path"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_remembered_repo "$DOTFILES_REPO"
}

@test "a failed clone leaves nothing behind" {
  run --separate-stderr dotyard init "$FAKE_MACHINE/no-such-repo"
  assert_exit_code 1
  assert_contains "$stderr" "couldn't clone"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$FAKE_HOME/.config/dotyard/dotyard.conf"
}

@test "a clone that fails halfway stays, and init says to remove it" {
  # git can download this repo, but writing its files fails.
  echo "* filter=broken" >"$DOTFILES_REPO/.gitattributes"
  git -C "$DOTFILES_REPO" add .gitattributes
  commit_in_repo "$DOTFILES_REPO" "test: use a filter"
  printf '[filter "broken"]\n  smudge = false\n  required = true\n' >>"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "the repo in ~/dotfiles is incomplete"
  assert_contains "$stderr" "Remove that folder"
  assert_not_contains "$stderr" "couldn't clone"
  if [[ ! -d $FAKE_HOME/dotfiles/.git ]]; then
    fail_test "expected the incomplete clone to stay"
  fi
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init says to remove the new folder when git init fails" {
  # A pretend git that can't make a repo. dotyard first asks for its version.
  printf '#!/bin/sh\ncase " $* " in *" --version "*) exit 0 ;; esac\nexit 1\n' >"$FAKE_MACHINE/commands/git"
  chmod 755 "$FAKE_MACHINE/commands/git"
  run --separate-stderr dotyard init
  assert_exit_code 1
  assert_contains "$stderr" "the repo in ~/dotfiles is incomplete"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init --dry-run changes nothing" {
  local home_before
  home_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard init --dry-run
  assert_exit_code 0
  assert_contains "$output" "dry run, would make a new dotfiles repo in ~/dotfiles"
  assert_not_contains "$output" "[SUCCESS]"
  run --separate-stderr dotyard init "$DOTFILES_REPO" --dry-run
  assert_exit_code 0
  assert_same_text "$home_before" "$(describe_home_and_repo)"
}

@test "init --dry-run with older settings stops only where the real run does" {
  echo "required: [git]" >"$FAKE_HOME/.config/dotyard/config.yml"
  # The real run makes or clones the repo first, so that it isn't there yet is no problem.
  run --separate-stderr dotyard init --dry-run
  assert_exit_code 0
  run --separate-stderr dotyard init "$DOTFILES_REPO" --dry-run
  assert_exit_code 0
  rm -r "$FAKE_MACHINE/program/manifests"
  run --separate-stderr dotyard init --dry-run
  assert_exit_code 1
  assert_contains "$stderr" "install dotyard again"
  assert_not_contains "$stderr" "the repo is in"
}

@test "init refuses an address with a password, and doesn't show or log it" {
  local address
  for address in "https://me:secret-word@example.com/dots.git" "https://me:pa/secret-word@example.com/dots" \
    "https://me:pa secret-word@example.com/dots" "ssh://me:pa/secret-word@example.com/dots" \
    "secret-word@example.com/owner/dots" "me:secret-word@example.com:dots" "secret-word"; do
    run --separate-stderr dotyard init --verbose "$address"
    assert_exit_code 2
    assert_not_contains "$output$stderr" "secret-word"
  done
  assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-word"
  assert_nothing_at "$FAKE_HOME/dotfiles"
}

@test "init accepts a folder on this machine with an @ in its path" {
  mkdir "$FAKE_MACHINE/me@work"
  cp -R "$DOTFILES_REPO" "$FAKE_MACHINE/me@work/dotfiles"
  cd "$FAKE_MACHINE/me@work"
  local address
  for address in "./me@home/dots" "../me@work/dotfiles" "~/me@work/dotfiles"; do
    run --separate-stderr dotyard init --dry-run "$address"
    assert_exit_code 0
    assert_contains "$output" "git clone -- $address"
  done
  run --separate-stderr dotyard init "$FAKE_MACHINE/me@work/dotfiles"
  assert_exit_code 0
  assert_remembered_repo "~/dotfiles"
}

@test "init accepts an SSH address" {
  run --separate-stderr dotyard init --dry-run "git@example.com:owner/dots.git"
  assert_exit_code 0
  assert_contains "$output" "git clone -- git@example.com:owner/dots.git"
}

@test "init works in its own repo when GIT_DIR names another one" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO= "GIT_DIR=$DOTFILES_REPO/.git" "GIT_WORK_TREE=$DOTFILES_REPO")
  local commit_before
  commit_before="$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  run --separate-stderr dotyard init
  assert_exit_code 0
  assert_same_text "$commit_before" "$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  assert_repo_unchanged
  assert_same_text "1" "$(git -C "$FAKE_HOME/dotfiles" rev-list --count HEAD)"
}

@test "init leaves a repo alone that another init makes at the same moment" {
  # A pretend mkdir. Just before it makes ~/dotfiles, the other init is done.
  cat >"$FAKE_MACHINE/commands/mkdir" <<EOF
#!/bin/sh
if [ "\$1" = "$FAKE_HOME/dotfiles" ]; then
  cp -R "$DOTFILES_REPO" "\$1"
fi
exec /bin/mkdir "\$@"
EOF
  chmod 755 "$FAKE_MACHINE/commands/mkdir"
  local address
  for address in "" "$DOTFILES_REPO"; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard init $address
    assert_exit_code 1
    assert_contains "$stderr" "~/dotfiles is already there; nothing changed"
    assert_not_contains "$output$stderr" "incomplete"
    assert_same_text "" "$(git -C "$FAKE_HOME/dotfiles" status --porcelain)"
    rm -rf "$FAKE_HOME/dotfiles"
  done
}

@test "init refuses a folder that can't be the repo, before it makes anything" {
  local home_before folder
  home_before="$(describe_home_and_repo)"
  for folder in "$FAKE_HOME" "~" "~/.config/" "$FAKE_HOME/new/../other" $'new\nfolder'; do
    run --separate-stderr dotyard init "$DOTFILES_REPO" --path "$folder"
    assert_exit_code 2
    assert_contains "$stderr" "the repo can't be"
    run --separate-stderr dotyard init --path "$folder"
    assert_exit_code 2
    assert_same_text "$home_before" "$(describe_home_and_repo)"
  done
}

@test "a repo whose config is a link isn't used, and nothing behind it is deleted" {
  mkdir "$FAKE_HOME/.config/fd"
  echo "mine" >"$FAKE_HOME/.config/fd/ignore"
  rm -r "$DOTFILES_REPO/config"
  ln -s "$FAKE_HOME/.config" "$DOTFILES_REPO/config"
  git -C "$DOTFILES_REPO" add --all
  commit_in_repo "$DOTFILES_REPO" "test: make config a link"
  run --separate-stderr dotyard init --path "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "is a link"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "is a link"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
  EXTRA_ENVIRONMENT=()
  run --separate-stderr dotyard add --force fd
  assert_exit_code 1
  assert_contains "$stderr" "is a link"
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "mine"
}

@test "init refuses addresses with a login, a command or a token in them" {
  local address
  for address in "HTTPS://secret-word@example.com/dots" "Http://me:secret-word@example.com/dots" \
    "ssh://me:secret-word@example.com/dots" "ext::sh -c secret-word/x" \
    "https://example.com/dots?token=secret-word"; do
    run --separate-stderr dotyard init "$address"
    assert_exit_code 2
    assert_not_contains "$output$stderr" "secret-word"
  done
  assert_nothing_at "$FAKE_HOME/dotfiles"
}

@test "init doesn't show a password when it gets too many words" {
  run --separate-stderr dotyard init "https://me:secret-word@example.com/dots" more
  assert_exit_code 2
  assert_contains "$stderr" "init takes one address"
  assert_not_contains "$output$stderr" "secret-word"
}

@test "messages on the terminal have no password in them" {
  local login
  # A password can have a / or an @ in it.
  for login in "me:secret-word" "me:secret-word/more" "me:pa/secret-word" "me:secret-word@pa/more"; do
    EXTRA_ENVIRONMENT=(DOTYARD_REPO="/https://$login@example.com/dots")
    run --separate-stderr dotyard list aliases
    assert_exit_code 1
    assert_contains "$stderr" "https://example.com/dots"
    assert_not_contains "$stderr" "secret-word"
  done
}

@test "an address with an @ in its path keeps the part after it, and the text around it" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO="/https://example.com/@me/dots")
  run --separate-stderr dotyard list aliases
  assert_exit_code 1
  assert_contains "$stderr" "DOTYARD_REPO is set to /https://me/dots, but that folder isn't there"
}

@test "init --path starts the setup screen without a warning about --path" {
  skip_without_terminal_support
  rm "$FAKE_HOME/.gitconfig"
  # An Enter for every question.
  run dotyard_with_answer $'\n\n\n\n' init --path "$DOTFILES_REPO"
  assert_exit_code 0
  assert_contains "$output" "starship"
  assert_not_contains "$output" "--path has no effect"
}

@test "init saves the full path of a relative DOTYARD_REPO" {
  cd "$FAKE_MACHINE"
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=dotfiles)
  run --separate-stderr dotyard init
  assert_exit_code 0
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  assert_remembered_repo "$DOTFILES_REPO"
}

@test "a slash at the end of DOTYARD_REPO gives no warning" {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO="$DOTFILES_REPO/")
  run --separate-stderr dotyard init --path "$DOTFILES_REPO"
  assert_exit_code 0
  assert_same_text "" "$stderr"
}

@test "init takes over older settings" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  printf 'required:\n  - git\n' >"$FAKE_HOME/.config/dotyard/config.yml"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 0
  assert_same_text "git" "$(tools_in_config required)"
  assert_remembered_repo "~/dotfiles"
}

@test "init names the mistake in a manifest that keeps it from taking over older settings" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  echo "required: [glow]" >"$FAKE_HOME/.config/dotyard/config.yml"
  echo "this is a mistake" >>"$FAKE_MACHINE/program/manifests/glow.conf"
  run --separate-stderr dotyard init --path "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$stderr" "manifests/glow.conf"
  assert_contains "$stderr" "install dotyard again"
  # The same command again wouldn't help.
  assert_not_contains "$stderr" "run: dotyard init"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "init doesn't replace the setting of a repo that isn't there now" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[settings]]\nrepo = /mnt/drive/dotfiles\n' >"$DOTYARD_CONFIG_FILE"
  local address
  for address in "" "$DOTFILES_REPO"; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard init $address
    assert_exit_code 1
    assert_contains "$stderr" "/mnt/drive/dotfiles"
    assert_contains "$stderr" "--path"
    assert_nothing_at "$FAKE_HOME/dotfiles"
    assert_remembered_repo "/mnt/drive/dotfiles"
  done
}

@test "a mistake in dotyard.conf isn't reported as a missing repo" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[settings]]\nrepoo = ~/code/dotfiles\n' >"$DOTYARD_CONFIG_FILE"
  local command_name
  for command_name in setup status link update init; do
    run --separate-stderr dotyard "$command_name"
    assert_exit_code 1
    assert_contains "$stderr" "run dotyard doctor"
    assert_not_contains "$output$stderr" "dotyard init"
  done
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "unknown key repoo"
  assert_not_contains "$output$stderr" "dotyard init"
}

@test "init says so when DOTYARD_REPO names another folder" {
  EXTRA_ENVIRONMENT=()
  run --separate-stderr dotyard init --path "$FAKE_HOME/other"
  assert_exit_code 0
  assert_contains "$stderr" "DOTYARD_REPO is set to $DOTFILES_REPO"
}

@test "without a dotfiles repo, setup explains what to do" {
  local arguments
  for arguments in "" setup; do
    # shellcheck disable=SC2086  # no argument at all for the empty one
    run --separate-stderr dotyard $arguments
    assert_exit_code 0
    assert_same_text "" "$stderr"
    assert_contains "$output" "dotyard init <git address or owner/repo>"
  done
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "without a dotfiles repo, commands that need one say to run init" {
  local command_line
  for command_line in link "link git" unlink "unlink git" "add git" "remove git" "list tools" \
    "list aliases" "list functions" status update doctor wipe "backup $FAKE_HOME/backup"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $command_line
    assert_exit_code 1
    assert_contains "$stderr" "doesn't know where your dotfiles repo is
  It is on this machine:  dotyard init --path <folder>"
  done
  # Nothing was cloned or made.
  assert_nothing_at "$FAKE_HOME/dotfiles"
  assert_nothing_at "$FAKE_HOME/Projects"
}

@test "init and doctor say how to install git when it is there but doesn't work" {
  # As on a new Mac, where git only offers to install the real one.
  printf '#!/bin/sh\necho "xcode-select: note: no developer tools were found" >&2\nexit 1\n' >"$FAKE_MACHINE/commands/git"
  printf '#!/bin/sh\nif [ "$1" = -s ]; then echo Darwin; else PATH=/usr/bin:/bin uname "$@"; fi\n' >"$FAKE_MACHINE/commands/uname"
  chmod 755 "$FAKE_MACHINE/commands/git" "$FAKE_MACHINE/commands/uname"
  run --separate-stderr dotyard init someone/dots
  assert_exit_code 1
  assert_contains "$stderr" "git isn't installed; run: xcode-select --install"
  assert_not_contains "$stderr" "private"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "git: not installed; run: xcode-select --install"

  # Not on a Mac.
  skip_on_macos
  rm "$FAKE_MACHINE/commands/uname"
  run --separate-stderr dotyard init someone/dots
  assert_exit_code 1
  assert_contains "$stderr" "git isn't installed; run: dotyard doctor fix"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "git: not installed (dotyard doctor fix repairs this)"
}

@test "a mistake in the gitconfig doesn't count as a missing git" {
  printf '[alias\n' >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard init "$DOTFILES_REPO"
  assert_exit_code 1
  assert_contains "$output$stderr" "bad config line 1 in file $FAKE_HOME/.gitconfig"
  assert_not_contains "$output$stderr" "git isn't installed"
  assert_nothing_at "$FAKE_HOME/dotfiles"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "bad config line 1 in file $FAKE_HOME/.gitconfig"
  assert_contains "$stderr" "git: it can't read its settings; to see where the mistake is, run: git --version"
  assert_not_contains "$output$stderr" "git: not installed"
  # git isn't installed again.
  run --separate-stderr dotyard doctor fix --force
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y git"
}
