#!/usr/bin/env bats
#
# dotyard archive puts away a tool: its links go, and its config moves from
# config/ to archive/ in the dotfiles repo. Nothing is ever lost or replaced.

load ../fake-machine

setup() {
  create_fake_machine
}

@test "archive removes the links and moves the config" {
  dotyard link git fd
  local ignore_text head_before
  ignore_text="$(cat "$DOTFILES_REPO/config/fd/ignore")"
  head_before="$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$DOTFILES_REPO/config/fd"
  assert_file_text "$DOTFILES_REPO/archive/fd/ignore" "$ignore_text"
  assert_same_text "git" "$(tools_in_config tools)"
  # The package stays, and nothing is committed.
  assert_contains "$(ls "$FAKE_MACHINE/installed-programs")" "fdfind"
  assert_same_text "$head_before" "$(git -C "$DOTFILES_REPO" rev-parse HEAD)"
}

@test "archive puts a backup back" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  run --separate-stderr dotyard archive --force git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
}

@test "an archived tool isn't a tool, until it is moved back" {
  dotyard link fd
  dotyard archive --force fd
  assert_same_text "git
starship" "$(dotyard list tools)"
  run --separate-stderr dotyard link fd
  assert_exit_code 2
  assert_contains "$stderr" "unknown tool: fd"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "already archived"

}

@test "the line that archive prints brings the tool back" {
  # A space in the path, so that the quotes count.
  mv "$DOTFILES_REPO" "$FAKE_MACHINE/my dotfiles"
  DOTFILES_REPO="$FAKE_MACHINE/my dotfiles"
  dotyard link fd
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  local bring_back_command
  bring_back_command="$(grep '^mv ' <<<"$output")"
  # The dotyard in that line is the function that runs it on the fake machine.
  eval "$bring_back_command"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_nothing_at "$DOTFILES_REPO/archive/fd"
  assert_repo_unchanged
}

@test "archive never replaces something in the archive, also with --force" {
  dotyard link git fd
  mkdir -p "$DOTFILES_REPO/archive/fd"
  echo "older" >"$DOTFILES_REPO/archive/fd/ignore"
  local files_before
  files_before="$(describe_home_and_repo)"
  # git could be archived, but nothing starts when one of the tools can't.
  run --separate-stderr dotyard archive --force git fd
  assert_exit_code 1
  assert_contains "$stderr" "archive/fd already exists"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "archive asks first" {
  skip_without_terminal_support
  dotyard link fd
  run dotyard_with_answer n archive fd
  assert_exit_code 1
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_repo_unchanged
  run dotyard_with_answer y archive fd
  assert_exit_code 0
  assert_nothing_at "$DOTFILES_REPO/config/fd"
}

@test "archive keeps a required tool without --force" {
  dotyard link --required fd
  run --separate-stderr dotyard archive fd
  assert_exit_code 1
  assert_contains "$stderr" "required"
  assert_repo_unchanged
}
# Runs dotyard archive --force, and checks that it stops before it changes
# anything. Argument 1: a part of the message. The rest: the tools.
assert_archive_refused() {
  local expected_message="$1" files_before
  shift
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard archive --force "$@"
  assert_exit_code 1
  assert_contains "$stderr" "$expected_message"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "archive stops when a link can't be removed" {
  dotyard link --required fd
  # A pretend rm that can't remove the link.
  printf '#!/bin/sh\ncase "$*" in *.config/fd) exit 1 ;; esac\nexec /bin/rm "$@"\n' >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "couldn't remove ~/.config/fd"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_same_text "fd" "$(tools_in_config required)"
  assert_repo_unchanged
}

@test "archive changes nothing when it can't make the archive folder" {
  dotyard link fd
  # A file where the folder has to go.
  touch "$DOTFILES_REPO/archive"
  assert_archive_refused "couldn't make archive/" fd
}

@test "archive refuses a tool with a changed system file" {
  dotyard link fd
  echo "changed" >"$FAKE_MACHINE/system-file"
  printf '\n[[fd.link]]\nfolder = ~/.config/fd\nignore = %s\n' "$FAKE_MACHINE/system-file" >>"$DOTYARD_CONFIG_FILE"
  assert_archive_refused "$FAKE_MACHINE/system-file differs" fd
}

@test "archive refuses when git would see an ignored file in archive/" {
  dotyard link fd
  echo "config/fd/token" >"$DOTFILES_REPO/.gitignore"
  echo "very-secret" >"$DOTFILES_REPO/config/fd/token"
  assert_archive_refused "config/fd/token" fd
  assert_not_contains "$output$stderr" "very-secret"
}

@test "archive takes ignored files along when git ignores them there too" {
  dotyard link fd
  # One rule for every folder, and one in the tool's own folder, which moves too.
  echo "token" >"$DOTFILES_REPO/.gitignore"
  echo "/cache" >"$DOTFILES_REPO/config/fd/.gitignore"
  touch "$DOTFILES_REPO/config/fd/token" "$DOTFILES_REPO/config/fd/cache"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  git -C "$DOTFILES_REPO" add .
  assert_not_contains "$(git -C "$DOTFILES_REPO" ls-files)" "token"
  assert_not_contains "$(git -C "$DOTFILES_REPO" ls-files)" "cache"
}

@test "archive refuses a tool whose files another tool links" {
  dotyard link fd
  printf '\n[[starship.link]]\n../fd/ignore = ~/.starship-ignore\n' >>"$DOTYARD_CONFIG_FILE"
  assert_archive_refused "starship links config/fd/ignore" fd
  # Together they can go.
  run --separate-stderr dotyard archive --force fd starship
  assert_exit_code 0
}

@test "archive refuses omarchy while the theme comes from it" {
  mkdir -p "$DOTFILES_REPO/config/omarchy/themes/my-theme"
  touch "$DOTFILES_REPO/config/omarchy/themes/my-theme/colors.toml"
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '[[settings]]\ntheme = my-theme\n' >"$DOTYARD_CONFIG_FILE"
  assert_archive_refused "the theme here is my-theme" omarchy
}

@test "archive refuses a name that leads out of config/" {
  run --separate-stderr dotyard archive --force ..
  assert_exit_code 2
  assert_contains "$stderr" "invalid tool name"
  assert_repo_unchanged
}

@test "doctor says that a tool in dotyard.conf is archived" {
  dotyard link fd
  # As after a git pull without dotyard.
  mkdir "$DOTFILES_REPO/archive"
  mv "$DOTFILES_REPO/config/fd" "$DOTFILES_REPO/archive/fd"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "archived in your dotfiles repo, skipped: fd"
}
