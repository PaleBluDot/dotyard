#!/usr/bin/env bats
#
# Configs that dotyard copies to a place outside the home folder, through the
# distro's real sudo. Installs no packages, but changes files in /etc and
# /var/lib, so it only runs in a container that is thrown away afterwards.

load ../fake-machine

SYSTEM_FILE="/etc/dotyard-test/ignore"
SYSTEM_BACKUP="/var/lib/dotyard/backup$SYSTEM_FILE"

setup_file() {
  if [[ ! -f /etc/dotyard-test-container ]]; then
    echo "These tests change files in /etc. Run them with: tests/run" >&2
    return 1
  fi
}

# The git tool gets one system file. The machine already has another version of
# it, which belongs to a user that isn't root.
setup() {
  create_fake_machine
  rm "$FAKE_MACHINE/commands/sudo"
  printf '[[git.link]]\nignore = %s\n' "$SYSTEM_FILE" >"$DOTYARD_CONFIG_FILE"
  sudo mkdir -p "$(dirname "$SYSTEM_FILE")"
  echo "from before" | sudo tee "$SYSTEM_FILE" >/dev/null
  sudo chown daemon "$SYSTEM_FILE"
}

teardown() {
  sudo rm -rf "$(dirname "$SYSTEM_FILE")" /var/lib/dotyard
}

# Puts a pretend sudo on the fake machine that first runs some lines of shell code.
# Argument 1: the lines. They end the script when the real sudo must not run.
create_fake_sudo() {
  printf '#!/bin/sh\n%s\nexec /usr/bin/sudo "$@"\n' "$1" >"$FAKE_MACHINE/commands/sudo"
  chmod 755 "$FAKE_MACHINE/commands/sudo"
}

# Commits a new version of the config of the system file.
# Argument 1: its text.
commit_new_version() {
  echo "$1" >"$DOTFILES_REPO/config/git/ignore"
  git -C "$DOTFILES_REPO" add .
  commit_in_repo "$DOTFILES_REPO" "feat: a new version"
}

# unlink leaves the real git package: dotyard didn't install it.

@test "a system file is backed up with its owner" {
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_same_text "root" "$(stat -c %U "$SYSTEM_FILE")"
  assert_same_text "daemon" "$(sudo stat -c %U "$SYSTEM_BACKUP")"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
}

@test "a backup that fails leaves the system file alone, and no half backup" {
  # A pretend sudo whose cp stops halfway: cp -pP <file> <backup>.
  create_fake_sudo 'if [ "$1" = cp ]; then echo half | /usr/bin/sudo tee "$4" >/dev/null; exit 1; fi'
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't back up $SYSTEM_FILE"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
  assert_nothing_at "$SYSTEM_BACKUP"
}

@test "without a backup folder the system file is left alone" {
  # A file where the folder has to go, so mkdir fails.
  sudo rm -rf /var/lib/dotyard
  sudo touch /var/lib/dotyard
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't make the backup folder"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
}

@test "the dry run says what happens with the old file" {
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "the old one is kept in"
  dotyard link --force git
  commit_new_version "a newer version"
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "it is an older version from your repo"
}

@test "a system file in a folder that only root can open is backed up and put back" {
  sudo chmod 700 "$(dirname "$SYSTEM_FILE")"
  # Without a terminal the question counts as a no.
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "from before" "$(sudo cat "$SYSTEM_FILE")"

  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_same_text "$(cat "$DOTFILES_REPO/config/git/ignore")" "$(sudo cat "$SYSTEM_FILE")"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
  # The backup isn't easier to read than the file was.
  assert_same_text "700" "$(stat -c %a "$(dirname "$SYSTEM_BACKUP")")"

  # The first backup is still found, now that only root can look there too.
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
  assert_same_text "edited" "$(sudo cat "$SYSTEM_BACKUP.edited-1")"

  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_same_text "from before" "$(sudo cat "$SYSTEM_FILE")"
}

@test "a dry run, doctor and status say that they can't check a file, without sudo" {
  dotyard link --force git
  sudo chmod 700 "$(dirname "$SYSTEM_FILE")"
  create_fake_sudo 'echo "$*" >>"$(dirname "$0")/../sudo-calls"; exit 1'
  run --separate-stderr dotyard link --dry-run git
  assert_exit_code 0
  assert_contains "$output" "can't check $SYSTEM_FILE"
  run --separate-stderr dotyard unlink --dry-run git
  assert_exit_code 0
  assert_contains "$output" "can't check $SYSTEM_FILE"
  run --separate-stderr dotyard doctor git
  assert_contains "$output$stderr" "can't be checked: only root can look in its folder"
  assert_not_contains "$output$stderr" "not linked"
  run --separate-stderr dotyard status git
  assert_contains "$output" "can't be checked: only root can look in its folder"
  assert_nothing_at "$FAKE_MACHINE/sudo-calls"
}

@test "a full temporary folder changes nothing in the system" {
  # A pretend sed that stops halfway when it fills in a system file, as on a full disk.
  printf '#!/bin/sh\ncase "$*" in *"|\\$HOME|"*) echo half; exit 4 ;; esac\nexec /bin/sed "$@"\n' \
    >"$FAKE_MACHINE/commands/sed"
  chmod 755 "$FAKE_MACHINE/commands/sed"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't write a temporary file for $SYSTEM_FILE"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
  assert_nothing_at "$SYSTEM_BACKUP"
}

@test "a copy that stops halfway leaves the old file in place" {
  # The last word is the file that install has to make.
  create_fake_sudo 'if [ "$1" = install ]; then for path in "$@"; do :; done; echo half | /usr/bin/sudo tee "$path" >/dev/null; exit 1; fi'
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "copying $SYSTEM_FILE failed"
  assert_same_text "from before" "$(cat "$SYSTEM_FILE")"
  assert_same_text "$(basename "$SYSTEM_FILE")" "$(ls -A "$(dirname "$SYSTEM_FILE")")"
}

@test "a link to a folder is replaced itself, and put back" {
  sudo mkdir "$(dirname "$SYSTEM_FILE")/folder"
  sudo ln -sfn folder "$SYSTEM_FILE"
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "$(cat "$DOTFILES_REPO/config/git/ignore")"
  assert_same_text "" "$(ls -A "$(dirname "$SYSTEM_FILE")/folder")"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_same_text "folder" "$(readlink "$SYSTEM_FILE")"
}

@test "unlink puts the old file back when the repo has a newer version" {
  dotyard link --force git
  commit_new_version "a newer version"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "from before"
  assert_nothing_at "$SYSTEM_BACKUP"
  assert_same_text "" "$(tools_in_config tools)"
}

@test "unlink leaves an edited system file, names the backup and keeps the tool" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "your file from before dotyard is at $SYSTEM_BACKUP"
  assert_file_text "$SYSTEM_FILE" "edited"
  assert_file_text "$SYSTEM_BACKUP" "from before"
  assert_same_text "git" "$(tools_in_config tools)"
}

# It can be the system's own file, that the user put in the repo.
@test "unlink leaves an older version that replaced nothing" {
  sudo rm "$SYSTEM_FILE"
  dotyard link git
  commit_new_version "a newer version"
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "$SYSTEM_FILE differs from config/git/ignore, so it stays"
  assert_contains "$stderr" "remove it yourself with: sudo rm $SYSTEM_FILE"
  assert_not_contains "$stderr" "dotyard link"
  assert_file_text "$SYSTEM_FILE" "$(git -C "$DOTFILES_REPO" show HEAD~1:config/git/ignore)"

  # An edited file can be the only copy, so it must not get the advice to delete it.
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "To undo it, run dotyard link git first: that keeps a copy when it was edited"
  assert_not_contains "$stderr" "sudo rm"
  assert_file_text "$SYSTEM_FILE" "edited"
}

@test "unlink has no problem with a file that dotyard never copied" {
  # git would be in dotyard.conf: dotyard adds what is installed.
  printf '[[starship.link]]\nstarship.toml = %s\n' "$SYSTEM_FILE" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard unlink starship
  assert_exit_code 0
  assert_contains "$stderr" "so it stays"
  assert_file_text "$SYSTEM_FILE" "from before"
}

@test "wipe reports a system file that stays" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 1
  assert_contains "$output" "your file from before dotyard is at $SYSTEM_BACKUP"
  assert_contains "$output" "this stays:"
  assert_contains "$output" "git: not all of its links and system files could be removed"
  assert_file_text "$SYSTEM_FILE" "edited"
}

@test "link --force keeps an edited system file next to the first backup" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_contains "$stderr" "$SYSTEM_BACKUP.edited-1"
  assert_file_text "$SYSTEM_BACKUP" "from before"
  assert_file_text "$SYSTEM_BACKUP.edited-1" "edited"
  echo "edited again" | sudo tee "$SYSTEM_FILE" >/dev/null
  dotyard link --force git
  assert_file_text "$SYSTEM_BACKUP.edited-1" "edited"
  assert_file_text "$SYSTEM_BACKUP.edited-2" "edited again"

  # dotyard's own older copy needs no backup: the repo has it.
  commit_new_version "a newer version"
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "a newer version"
  assert_nothing_at "$SYSTEM_BACKUP.edited-3"
}

@test "setup's summary names a system file that only root can see" {
  sudo chmod 700 "$(dirname "$SYSTEM_FILE")"
  EXTRA_ENVIRONMENT=(TERM=xterm)
  ln -s "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "git" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer n
  assert_contains "$output" "$SYSTEM_FILE (if it is there: only root can see that"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_FILE")"
}

# A closed backup folder, and a sudo that fails once when dotyard looks for the backup,
# as after a wrong password.
make_backup_check_fail_once() {
  sudo chmod 700 /var/lib/dotyard
  create_fake_sudo 'if [ "$1 $2" = "test -e" ] && mkdir "$(dirname "$0")/../failed-once" 2>/dev/null; then exit 1; fi'
}

@test "link never writes over the first backup when sudo fails once" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  make_backup_check_fail_once
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't check that $SYSTEM_BACKUP is free"
  assert_file_text "$SYSTEM_FILE" "edited"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
}

@test "unlink removes nothing when sudo fails once at the check for a backup" {
  dotyard link --force git
  make_backup_check_fail_once
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't check for a backup at $SYSTEM_BACKUP"
  assert_file_text "$SYSTEM_FILE" "$(cat "$DOTFILES_REPO/config/git/ignore")"
  assert_same_text "from before" "$(sudo cat "$SYSTEM_BACKUP")"
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "an old commit with a submodule runs no program from the repo's gitconfig" {
  local program_ran="$FAKE_MACHINE/program-ran"
  # git asks this pretend server for a commit that it doesn't have.
  printf '[remote "x"]\n\tpromisor = true\n\turl = ssh://example.invalid/a\n[core]\n\tsshCommand = "touch %s; false"\n' \
    "$program_ran" >"$DOTFILES_REPO/config/git/gitconfig"
  git -C "$DOTFILES_REPO" add .
  git -C "$DOTFILES_REPO" update-index --add --cacheinfo \
    "160000,1234567890123456789012345678901234567890,config/git/ignore"
  commit_in_repo "$DOTFILES_REPO" "feat: a submodule"
  commit_new_version "a normal file again"
  printf 'gitconfig = ~/.gitconfig\n' >>"$DOTYARD_CONFIG_FILE"
  dotyard link --force git
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  run --separate-stderr dotyard link --dry-run git
  assert_exit_code 0
  dotyard unlink --dry-run git || true
  run --separate-stderr dotyard link --force git
  assert_exit_code 0
  assert_file_text "$SYSTEM_BACKUP.edited-1" "edited"
  assert_nothing_at "$program_ran"
}

# Archives git with only git, as a pull of such a commit does.
archive_git_without_dotyard() {
  mkdir "$DOTFILES_REPO/archive"
  git -C "$DOTFILES_REPO" mv config/git archive/git
  commit_in_repo "$DOTFILES_REPO" "refactor: archive git"
}

@test "unlink puts the old file back for an archived tool" {
  dotyard link --force git
  archive_git_without_dotyard
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_file_text "$SYSTEM_FILE" "from before"
}

@test "unlink names an edited system file of an archived tool, also in a closed folder" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  sudo chmod 700 "$(dirname "$SYSTEM_FILE")"
  archive_git_without_dotyard
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "your file from before dotyard is at $SYSTEM_BACKUP"
  assert_not_contains "$stderr" "sed:"
  assert_not_contains "$stderr" "dotyard link"
  assert_same_text "edited" "$(sudo cat "$SYSTEM_FILE")"
  assert_same_text "git" "$(tools_in_config tools)"

  # The advice works.
  assert_contains "$stderr" "Move $SYSTEM_FILE to another place yourself, then run dotyard unlink git"
  sudo mv "$SYSTEM_FILE" "$FAKE_MACHINE/edited-file"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_same_text "from before" "$(sudo cat "$SYSTEM_FILE")"
  assert_same_text "" "$(tools_in_config tools)"
}

@test "the advice for a system file whose config was deleted from the repo works too" {
  dotyard link --force git
  echo "edited" | sudo tee "$SYSTEM_FILE" >/dev/null
  rm -r "$DOTFILES_REPO/config/git"
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "Move $SYSTEM_FILE to another place yourself, then run dotyard unlink git"
  assert_not_contains "$stderr" "dotyard link"
  sudo mv "$SYSTEM_FILE" "$FAKE_MACHINE/edited-file"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "from before"
}

@test "unlink and wipe put the old file back when dotyard's copy is gone" {
  dotyard link --force git
  sudo rm "$SYSTEM_FILE"
  run --separate-stderr dotyard unlink --dry-run git
  assert_exit_code 0
  assert_nothing_at "$SYSTEM_FILE"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "from before"
  assert_same_text "daemon" "$(stat -c %U "$SYSTEM_FILE")"
  assert_nothing_at "$SYSTEM_BACKUP"

  dotyard link --force git
  sudo rm "$SYSTEM_FILE"
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 0
  assert_file_text "$SYSTEM_FILE" "from before"
}

@test "unlink keeps the backup when root can't confirm that its place is free" {
  dotyard link --force git
  sudo rm "$SYSTEM_FILE"
  create_fake_sudo "case \"\$*\" in \"test ! -e $SYSTEM_FILE\") exit 1 ;; esac"
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't check that nothing is at $SYSTEM_FILE"
  assert_nothing_at "$SYSTEM_FILE"
  assert_file_text "$SYSTEM_BACKUP" "from before"
  assert_same_text "git" "$(tools_in_config tools)"
}
