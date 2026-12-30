#!/usr/bin/env bats
#
# dotyard add takes a config folder into the dotfiles repo, dotyard remove
# undoes that. The tests use a made-up config for bat.

load ../fake-machine

setup() {
  create_fake_machine
}

# Makes ~/.config/bat with one file in it.
create_bat_config() {
  mkdir "$FAKE_HOME/.config/bat"
  echo "--style=plain" >"$FAKE_HOME/.config/bat/config"
}

@test "add copies the folder, links it and keeps a backup" {
  create_bat_config
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_file_text "$DOTFILES_REPO/config/bat/config" "--style=plain"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  assert_file_text "$FAKE_HOME/.config/bat.bak/config" "--style=plain"
  assert_contains "$(tools_in_config tools)" "bat"
  run --separate-stderr dotyard list tools
  assert_contains "$output" "bat"
}

@test "add and remove leave the old script's manifest.yml alone, and write no section" {
  # bat's own manifest and the defaults fit, so there is nothing to write.
  local config_before
  dotyard link git
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  create_bat_config
  dotyard add bat
  assert_same_text "" "$(git -C "$DOTFILES_REPO" status --porcelain config/dotfiles)"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat."
  dotyard remove bat
  assert_repo_unchanged
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"
}

@test "add writes the link that the manifest doesn't have, and remove takes it away" {
  # The manifest of mise links one file, so the whole folder has to be written.
  mkdir "$FAKE_HOME/.config/mise"
  echo "my own" >"$FAKE_HOME/.config/mise/other-file"
  run --separate-stderr dotyard add mise
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/mise" mise
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise.link]]
folder = ~/.config/mise"
  run --separate-stderr dotyard remove mise
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/mise/other-file" "my own"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise.link]]"
}

@test "add doesn't leave a guess for a package that link would install" {
  mkdir "$FAKE_HOME/.config/my-own-tool"
  echo "my own" >"$FAKE_HOME/.config/my-own-tool/settings"
  run --separate-stderr dotyard add my-own-tool
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[my-own-tool.package]]"
  dotyard link my-own-tool || true
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y my-own-tool"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install my-own-tool"
  run --separate-stderr dotyard remove my-own-tool
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/my-own-tool/settings" "my own"
}

@test "remove leaves a package section and names it" {
  create_bat_config
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[bat.package]]\napt = my-bat\nbrew = my-bat\n' >"$DOTYARD_CONFIG_FILE"
  dotyard add bat
  run --separate-stderr dotyard remove bat
  assert_exit_code 0
  assert_contains "$stderr" "left [[bat.package]] in dotyard.conf"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]
apt = my-bat
brew = my-bat"
}

@test "add refuses a tool that wouldn't be linked here, and changes nothing" {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[bat.link]]\nconfig = ~/.batrc\n' >"$DOTYARD_CONFIG_FILE"
  create_bat_config
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "[[bat.link]]"
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_repo_unchanged
}

@test "add and remove refuse a folder that isn't a tool" {
  mkdir "$DOTFILES_REPO/config/shell" "$FAKE_HOME/.config/shell"
  echo "alias" >"$DOTFILES_REPO/config/shell/aliases"
  run --separate-stderr dotyard add --force shell
  assert_exit_code 1
  run --separate-stderr dotyard remove --force shell
  assert_exit_code 1
  assert_file_text "$DOTFILES_REPO/config/shell/aliases" "alias"
}

@test "add refuses a config that doesn't exist" {
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "does not exist"
  assert_repo_unchanged
}

@test "add refuses a tool the repo already has" {
  mkdir "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard add fd
  assert_exit_code 1
  assert_contains "$stderr" "already exists in the repo"
  assert_repo_unchanged
}

# Makes ~/.config/bat.bak, a backup from an earlier time.
create_older_bat_backup() {
  mkdir "$FAKE_HOME/.config/bat.bak"
  echo "older" >"$FAKE_HOME/.config/bat.bak/config"
}

@test "add stops at an older .bak and changes nothing" {
  create_bat_config
  create_older_bat_backup
  # The first run writes dotyard.conf. This is about the run after it.
  dotyard link git
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard add bat
  assert_exit_code 1
  assert_contains "$stderr" "old backup"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  # A dry run says the same.
  run --separate-stderr dotyard add --dry-run bat
  assert_exit_code 1
  assert_contains "$stderr" "old backup"
}

@test "add --force stops at an older .bak too" {
  create_bat_config
  create_older_bat_backup
  run --separate-stderr dotyard add --force bat
  assert_exit_code 1
  assert_contains "$stderr" "old backup ~/.config/bat.bak"
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_file_text "$FAKE_HOME/.config/bat.bak/config" "older"
  assert_repo_unchanged
}

# Makes ~/.config/fd with a file in it. The repo has another config/fd.
create_fd_config() {
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
}

# Checks that add has undone everything: the config is in its place, and the repo is
# as it was, also without files that git ignores.
assert_fd_was_not_added() {
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_nothing_at "$FAKE_HOME/.config/fd.bak"
  assert_same_text "" "$(git -C "$DOTFILES_REPO" status --porcelain --ignored)"
}

@test "add --force keeps the older copy outside the repo, and the config with its git history" {
  local older_text
  older_text="$(cat "$DOTFILES_REPO/config/fd/ignore")"
  create_fd_config
  git init --quiet --template= "$FAKE_HOME/.config/fd"
  git -C "$FAKE_HOME/.config/fd" add .
  commit_in_repo "$FAKE_HOME/.config/fd" "feat: only here"
  run --separate-stderr dotyard add --force fd
  assert_exit_code 0
  assert_contains "$output$stderr" "~/.config/fd.repo.bak"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_file_text "$DOTFILES_REPO/config/fd/ignore" "my own"
  assert_nothing_at "$DOTFILES_REPO/config/fd/.git"
  assert_file_text "$FAKE_HOME/.config/fd.repo.bak/ignore" "$older_text"
  # It can hold secrets, so nobody else can open the folder.
  assert_same_text "drwx------" "$(ls -ld "$FAKE_HOME/.config/fd.repo.bak" | cut -c1-10)"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own"
  assert_contains "$(git -C "$FAKE_HOME/.config/fd.bak" log --oneline)" "only here"
}

@test "add --force keeps a git repo and ignored files that the older copy has inside" {
  local fd_in_repo="$DOTFILES_REPO/config/fd"
  create_fd_config
  # git says nothing about a .git in a folder that it already tracks.
  git init --quiet --template= "$fd_in_repo"
  git -C "$fd_in_repo" add .
  commit_in_repo "$fd_in_repo" "feat: only in here"
  mkdir -p "$DOTFILES_REPO/.git/info"
  echo "token" >"$DOTFILES_REPO/.git/info/exclude"
  echo "very-secret" >"$fd_in_repo/token"
  run --separate-stderr dotyard add --force fd
  assert_exit_code 0
  assert_contains "$(git -C "$FAKE_HOME/.config/fd.repo.bak" log --oneline)" "only in here"
  assert_file_text "$FAKE_HOME/.config/fd.repo.bak/token" "very-secret"
}

@test "add --force keeps what a git filter hides" {
  local fd_in_repo="$DOTFILES_REPO/config/fd"
  create_fd_config
  # This filter takes a token out of what git saves, so git sees no change.
  git -C "$DOTFILES_REPO" config filter.hide-token.clean "sed 's/^token=.*/token=X/'"
  echo "ignore filter=hide-token" >"$fd_in_repo/.gitattributes"
  echo "token=very-secret" >"$fd_in_repo/ignore"
  git -C "$DOTFILES_REPO" add .
  commit_in_repo "$DOTFILES_REPO" "feat: hide the token"
  assert_repo_unchanged
  run --separate-stderr dotyard add --force fd
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/fd.repo.bak/ignore" "token=very-secret"
}

@test "add --force keeps the older copy of a single file too" {
  echo "my own" >"$FAKE_HOME/.config/my-tool.toml"
  echo "older" >"$DOTFILES_REPO/config/my-tool.toml"
  run --separate-stderr dotyard add --force my-tool.toml
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/my-tool.toml" my-tool.toml
  assert_file_text "$DOTFILES_REPO/config/my-tool.toml" "my own"
  assert_file_text "$FAKE_HOME/.config/my-tool.toml.repo.bak" "older"
  assert_same_text "-rw-------" "$(ls -ld "$FAKE_HOME/.config/my-tool.toml.repo.bak" | cut -c1-10)"
}

@test "add stops at an older .repo.bak or an unfinished copy, and changes nothing" {
  local place_in_the_way files_before
  create_fd_config
  # The first run writes dotyard.conf. This is about the runs after it.
  dotyard link git
  for place_in_the_way in "$FAKE_HOME/.config/fd.repo.bak" "$DOTFILES_REPO/config/.fd.dotyard-new"; do
    mkdir "$place_in_the_way"
    echo "only here" >"$place_in_the_way/ignore"
    files_before="$(describe_home_and_repo)"
    run --separate-stderr dotyard add --force fd
    assert_exit_code 1
    assert_contains "$stderr" "${place_in_the_way##*/} is in the way"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
    rm -r "$place_in_the_way"
  done
}

@test "add refuses a config with links into the repo, also with --force" {
  # dotyard links single files of git in ~/.config/git.
  dotyard link git
  local force_flag files_before
  files_before="$(describe_home_and_repo)"
  for force_flag in "" --force; do
    # Not quoted on purpose: without the flag there is no argument.
    run --separate-stderr dotyard add $force_flag git
    assert_exit_code 1
    assert_contains "$stderr" "dotyard unlink git"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done
}

@test "add refuses a config that is a broken link or leads into the repo" {
  dotyard link git
  local link_target files_before
  for link_target in "$FAKE_HOME/gone" "$DOTFILES_REPO/config/fd/gone" "$DOTFILES_REPO/config/starship"; do
    ln -s "$link_target" "$FAKE_HOME/.config/fd"
    files_before="$(describe_home_and_repo)"
    run --separate-stderr dotyard add --force fd
    assert_exit_code 1
    assert_contains "$stderr" "dotyard unlink fd"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
    rm "$FAKE_HOME/.config/fd"
  done
}

@test "add that can't copy one tool changes nothing of it and goes on with the next" {
  create_fd_config
  create_bat_config
  # A pretend cp that stops halfway through fd, as on a full disk.
  replace_command cp 'case "$*" in
  *.config/fd*) mkdir "$DOTFILES_REPO_IN_TEST/config/.fd.dotyard-new"; exit 1 ;;
esac
exec /bin/cp "$@"'
  EXTRA_ENVIRONMENT+=("DOTFILES_REPO_IN_TEST=$DOTFILES_REPO")
  run --separate-stderr dotyard add --force fd bat
  assert_exit_code 1
  assert_contains "$stderr" "your config ~/.config/fd is untouched"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  rm -r "$DOTFILES_REPO/config/bat"
  assert_fd_was_not_added
}

@test "add --force that can't link puts the older copy back in the repo" {
  create_fd_config
  replace_command ln 'exit 1'
  run --separate-stderr dotyard add --force fd
  assert_exit_code 1
  assert_contains "$stderr" "your config ~/.config/fd is untouched"
  assert_fd_was_not_added
}

@test "add that can't link writes no section in dotyard.conf" {
  dotyard link git
  mkdir "$FAKE_HOME/.config/mise"
  replace_command ln 'exit 1'
  run --separate-stderr dotyard add mise
  assert_exit_code 1
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise."
}

@test "Ctrl-C while add copies leaves the config alone and no half copy in its place" {
  create_bat_config
  # Exit code 130 is a command that Ctrl-C stopped.
  replace_command cp 'mkdir -p "$3"; echo half >"$3/half"; exit 130'
  run --separate-stderr dotyard add bat
  assert_exit_code 130
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_repo_unchanged
  # Nothing is in the way of a second try.
  rm "$FAKE_MACHINE/commands/cp"
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_file_text "$DOTFILES_REPO/config/bat/config" "--style=plain"
}

@test "Ctrl-C while add --force links puts everything back" {
  create_fd_config
  replace_command ln 'exit 130'
  run --separate-stderr dotyard add --force fd
  assert_exit_code 130
  assert_fd_was_not_added
  assert_nothing_at "$FAKE_HOME/.config/fd.repo.bak"
}

@test "Ctrl-C when add has just made the link says where the config is" {
  create_fd_config
  replace_command ln '/bin/ln "$@"; exit 130'
  run --separate-stderr dotyard add --force fd
  assert_exit_code 130
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_contains "$output$stderr" "~/.config/fd is a link now; what was there is at ~/.config/fd.bak"
  assert_not_contains "$stderr" "couldn't put"
}

@test "add shows the lines for dotyard.conf when it can't write them, and finishes later" {
  dotyard link git
  mkdir "$FAKE_HOME/.config/mise"
  echo "my own" >"$FAKE_HOME/.config/mise/other-file"
  # A pretend mv that can't put a new dotyard.conf in place.
  replace_command mv 'case "$*" in *dotyard.conf) exit 1 ;; esac
exec /bin/mv "$@"'
  run --separate-stderr dotyard add mise
  assert_exit_code 1
  assert_contains "$stderr" "[[mise.link]]
folder = ~/.config/mise
[[tools]]
mise"
  assert_linked_to_repo "$FAKE_HOME/.config/mise" mise
  assert_file_text "$FAKE_HOME/.config/mise.bak/other-file" "my own"
  rm "$FAKE_MACHINE/commands/mv"
  run --separate-stderr dotyard add mise
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[mise.link]]"
  assert_contains "$(tools_in_config tools)" "mise"
}

@test "add --force keeps a single file that is linked already" {
  echo "my own" >"$FAKE_HOME/.config/my-tool.toml"
  dotyard add my-tool.toml
  run --separate-stderr dotyard add --force my-tool.toml
  assert_contains "$stderr" "already linked"
  assert_file_text "$DOTFILES_REPO/config/my-tool.toml" "my own"
}

# Makes bat look like an installed command.
create_bat_command() {
  printf '#!/bin/sh\necho "bat 1.0"\n' >"$FAKE_MACHINE/installed-programs/bat"
  chmod 755 "$FAKE_MACHINE/installed-programs/bat"
}

# Puts a pretend program in front of the real one.
# Argument 1: its name. Argument 2: its code.
replace_command() {
  rm -f "$FAKE_MACHINE/commands/$1"
  printf '#!/bin/sh\n%s\n' "$2" >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

@test "add doesn't take dpkg's note about a diversion for a package" {
  skip_on_macos
  create_bat_config
  create_bat_command
  # What the real dpkg prints for a file that another package has moved.
  replace_command dpkg 'if [ "$1" = -S ]; then
  echo "diversion by other-package from: /usr/bin/bat"
  echo "diversion by other-package to: /usr/bin/bat.original"
  echo "bat, bat-extras: /usr/bin/bat"
fi'
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_contains "$output$stderr" "detected package on debian: bat (apt)"
  # bat's manifest has that package already.
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]"
}

@test "add doesn't take winget's message for a package" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "" "" "No installed package found matching input criteria."
exit 1'
  run --separate-stderr dotyard add bat
  assert_exit_code 0
  assert_not_contains "$output$stderr" "detected package"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]"
}

@test "add saves the Id that winget lists" {
  create_bat_config
  replace_command uname 'if [ "$1" = -s ]; then echo MINGW64_NT-10.0; else PATH=/usr/bin:/bin uname "$@"; fi'
  replace_command winget 'printf "%s\n" "Name Id          Version" "------------------------" "bat  someone.bat 1.0"'
  dotyard add bat
  # Another package than the one in bat's manifest, so it has to be saved.
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "[[bat.package]]
winget = someone.bat"
}

# Makes a file as dotyard fills it in from a password manager. Argument 1: its path.
create_filled_in_file() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "# GENERATED FILE: do not edit. Changes here are overwritten." "token = made-up-secret" >"$1"
}

@test "add never copies a file with real secrets into the repo, also with --force" {
  local secret_file force_flag files_before
  # The first run writes dotyard.conf. This is about the runs after it.
  dotyard link git
  # Also in a folder and under another name.
  for secret_file in bat/token bat/folder/token.bak fd/ignore; do
    create_filled_in_file "$FAKE_HOME/.config/$secret_file"
    files_before="$(describe_home_and_repo)"
    for force_flag in "" --force --dry-run; do
      # Not quoted on purpose: without the flag there is no argument.
      run --separate-stderr dotyard add $force_flag "${secret_file%%/*}"
      assert_exit_code 1
      assert_contains "$stderr" "~/.config/$secret_file can have real secrets in it"
      assert_same_text "$files_before" "$(describe_home_and_repo)"
    done
    rm -r "$FAKE_HOME/.config/${secret_file%%/*}"
  done
}

@test "add finds a file with real secrets behind a link and as a single file" {
  local tool
  create_filled_in_file "$FAKE_HOME/other/token"
  mkdir "$FAKE_HOME/.config/bat"
  ln -s "$FAKE_HOME/other/token" "$FAKE_HOME/.config/bat/token"
  ln -s "$FAKE_HOME/other" "$FAKE_HOME/.config/my-folder"
  ln -s "$FAKE_HOME/other/token" "$FAKE_HOME/.config/my-link.toml"
  create_filled_in_file "$FAKE_HOME/.config/my-tool.toml"
  for tool in bat my-folder my-link.toml my-tool.toml; do
    run --separate-stderr dotyard add --force "$tool"
    assert_exit_code 1
    assert_contains "$stderr" "can have real secrets in it"
    assert_nothing_at "$DOTFILES_REPO/config/$tool"
  done
}

# Checks that add refuses a tool, names a file, and copies nothing.
# Argument 1: the tool. Argument 2: the file, as in the message.
assert_add_refuses_secrets() {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard add --force "$1"
  assert_exit_code 1
  assert_contains "$stderr" "$2 can have real secrets in it"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "add knows a filled-in file by its place, also without the header" {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "token = {{ op://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  dotyard link --force git
  local secret_file="$FAKE_HOME/.config/git/ignore"
  # Only the value is left, and a backup of that.
  echo "made-up-secret" >"$secret_file"
  cp "$secret_file" "$secret_file.bak"
  assert_add_refuses_secrets git "~/.config/git/ignore"
  assert_contains "$stderr" "~/.config/git/ignore.bak can have real secrets in it"
  assert_contains "$stderr" "Giving them another name isn't enough"
  # Without the file, the backup still counts.
  rm "$secret_file"
  assert_add_refuses_secrets git "~/.config/git/ignore.bak"
}

@test "add knows the place of a secret of another tool, also after its link is gone" {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "{{ op://vault/item/field }}" >"$DOTFILES_REPO/config/git/token"
  printf '[[git.link]]\ntoken = ~/.config/newtool/config\n' >"$DOTYARD_CONFIG_FILE"
  # Before dotyard has filled it in: only the link names the place.
  mkdir "$FAKE_HOME/.config/newtool"
  echo "made-up-secret" >"$FAKE_HOME/.config/newtool/config"
  dotyard list tools
  assert_add_refuses_secrets newtool "~/.config/newtool/config"
  # After that, the machine remembers it.
  dotyard link --force git
  echo "made-up-secret" >"$FAKE_HOME/.config/newtool/config"
  echo "nothing secret" >"$DOTFILES_REPO/config/git/token"
  assert_add_refuses_secrets newtool "~/.config/newtool/config"
}

@test "add knows a copy of a filled-in file that was changed at the top" {
  mkdir "$FAKE_HOME/.config/bat"
  # The first run writes dotyard.conf. This is about the run after it.
  dotyard link git
  printf '%s\n' "# my own line" "# Source: somewhere" "# Source-SHA256: 0123" "made-up-secret" \
    >"$FAKE_HOME/.config/bat/copy"
  assert_add_refuses_secrets bat "~/.config/bat/copy"
}

@test "remove puts everything back as it was before add" {
  create_bat_config
  dotyard add bat
  run --separate-stderr dotyard remove bat
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_nothing_at "$FAKE_HOME/.config/bat.bak"
  assert_nothing_at "$DOTFILES_REPO/config/bat"
  assert_not_contains "$(tools_in_config tools)" "bat"
  run --separate-stderr dotyard list tools
  assert_not_contains "$output" "bat"
}

@test "remove without a backup needs --force" {
  create_bat_config
  dotyard add bat
  rm -r "$FAKE_HOME/.config/bat.bak"
  run --separate-stderr dotyard remove bat
  assert_exit_code 1
  assert_contains "$stderr" "no backup"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  run --separate-stderr dotyard remove --force bat
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/bat"
}

@test "remove refuses a required tool, except with --force" {
  create_bat_config
  dotyard add bat
  dotyard link git
  awk '{ print } $0 == "[[required]]" { print "bat" }' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard remove bat
  assert_exit_code 1
  assert_contains "$stderr" "required"
  assert_linked_to_repo "$FAKE_HOME/.config/bat" bat
  run --separate-stderr dotyard remove --force bat
  assert_exit_code 0
  assert_same_text "" "$(tools_in_config required)"
}

@test "add never takes in a folder that has the dotfiles repo in it" {
  create_bat_config
  mv "$DOTFILES_REPO" "$FAKE_HOME/.config/bat/my-dotfiles"
  DOTFILES_REPO="$FAKE_HOME/.config/bat/my-dotfiles"
  run --separate-stderr dotyard add --force bat
  assert_exit_code 1
  assert_contains "$stderr" "your dotfiles repo is in ~/.config/bat"
  assert_file_text "$FAKE_HOME/.config/bat/config" "--style=plain"
  assert_repo_unchanged
}
