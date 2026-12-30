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
  assert_archive_refused "$FAKE_MACHINE/system-file (differs" fd
}

# The names can say something private, and other people can read the journal.
@test "archive names ignored files on the terminal and in the log, not in the journal" {
  skip_on_macos
  dotyard link fd
  echo "config/fd/token" >"$DOTFILES_REPO/.gitignore"
  echo "very-secret" >"$DOTFILES_REPO/config/fd/token"
  assert_archive_refused "config/fd/token (ignored by git)" fd
  assert_not_contains "$output$stderr" "very-secret"
  assert_contains "$(cat "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "config/fd/token"
  assert_not_contains "$(cat "$JOURNAL")" "token"
}

@test "archive refuses ignored files, whatever rule ignores them" {
  dotyard link fd
  # One rule in the tool's own folder, one for the whole repo, and one that is only
  # on this machine, for a file in a folder with nothing committed.
  echo "/cache" >"$DOTFILES_REPO/config/fd/.gitignore"
  echo "token" >"$DOTFILES_REPO/.gitignore"
  mkdir "$DOTFILES_REPO/config/fd/new" "$DOTFILES_REPO/.git/info"
  echo "*.key" >"$DOTFILES_REPO/.git/info/exclude"
  touch "$DOTFILES_REPO/config/fd/"{cache,token,new/my.key,new/other}
  assert_archive_refused "config/fd/cache (ignored" fd
  assert_contains "$stderr" "config/fd/token (ignored"
  assert_contains "$stderr" "config/fd/new/my.key (ignored"
}

@test "archive refuses a file with a git filter" {
  dotyard link fd
  echo "config/fd/** filter=git-crypt" >"$DOTFILES_REPO/.gitattributes"
  assert_archive_refused "config/fd/ignore (has a git filter)" fd
}

@test "archive refuses a tool with a submodule" {
  dotyard link fd
  # Any commit will do: git only keeps its number.
  git -C "$DOTFILES_REPO" update-index --add --cacheinfo \
    "160000,$(git -C "$DOTFILES_REPO" rev-parse HEAD),config/fd/plugin"
  assert_archive_refused "config/fd/plugin (a submodule)" fd
}

# git add would only commit that the config is gone.
@test "archive refuses when git would ignore the config in archive/" {
  dotyard link fd
  # The second rule only takes another file back in.
  printf '/archive/*\n!/archive/other\n' >"$DOTFILES_REPO/.gitignore"
  assert_archive_refused "archive/fd/ignore (git would ignore it there; change the rule .gitignore:1:/archive/*)" fd
  # A name that git puts quotes around.
  touch "$DOTFILES_REPO/config/fd/"$'tab\there'
  printf 'archive/**/tab*\n' >"$DOTFILES_REPO/.gitignore"
  assert_archive_refused ".gitignore:1:archive/**/tab*" fd
  # This rule doesn't count, because the next one takes everything back in.
  printf '/archive/*\n!/archive/fd\n' >"$DOTFILES_REPO/.gitignore"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
}

@test "archive refuses when git would ignore the config on its way back" {
  dotyard link fd
  # git has this file already, so the rule does nothing until it is added again.
  echo "/config/fd/" >"$DOTFILES_REPO/.gitignore"
  assert_archive_refused "config/fd/ignore (git would ignore it there; change the rule .gitignore:1:/config/fd/)" fd
  # The same when the rule is new and the tool is in the archive.
  rm "$DOTFILES_REPO/.gitignore"
  dotyard archive --force fd
  echo "/config/fd/" >"$DOTFILES_REPO/.gitignore"
  assert_archive_refused ".gitignore:1:/config/fd/" fd
  assert_not_contains "$output$stderr" "mv "
}

@test "archive refuses links to folders" {
  dotyard link fd
  ln -s fd "$DOTFILES_REPO/config/other-name"
  assert_archive_refused "config/other-name (a link to config/fd)" fd
  assert_archive_refused "config/other-name (a link)" other-name
  rm "$DOTFILES_REPO/config/other-name"
  mkdir "$FAKE_MACHINE/somewhere-else"
  ln -s "$FAKE_MACHINE/somewhere-else" "$DOTFILES_REPO/archive"
  assert_archive_refused "archive (a link)" fd
}

@test "archive refuses when git can't say which files it ignores" {
  dotyard link fd
  echo "broken" >"$DOTFILES_REPO/.git/index"
  assert_archive_refused "git can't say" fd
}

@test "archive never puts a config inside a folder that is in archive/ by then" {
  dotyard link fd
  # A pretend rm that makes the folder while archive runs.
  printf '#!/bin/sh\nmkdir -p "%s"\nexec /bin/rm "$@"\n' "$DOTFILES_REPO/archive/fd" >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "archive/fd is there now"
  assert_nothing_at "$DOTFILES_REPO/archive/fd/fd"
  assert_repo_unchanged
}

@test "archive says what to do when the move fails" {
  dotyard link fd
  printf '#!/bin/sh\ncase "$*" in *archive/fd) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 1
  assert_contains "$stderr" "incomplete archive/fd"
  assert_same_text "fd git" "$(tools_in_config tools)"
  assert_repo_unchanged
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
  assert_contains "$stderr" "unknown tool: .."
  assert_repo_unchanged
}

@test "after a plain git pull, doctor names the command that removes the links" {
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link git fd
  mkdir "$DOTFILES_REPO/archive"
  mv "$DOTFILES_REPO/config/fd" "$DOTFILES_REPO/archive/fd"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "dotyard unlink fd"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_same_text "git" "$(tools_in_config tools)"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}

@test "after a plain git pull, unlink also removes an old link to the whole folder" {
  dotyard link git
  rm -r "$FAKE_HOME/.config/git"
  ln -s "$DOTFILES_REPO/config/git" "$FAKE_HOME/.config/git"
  mkdir "$DOTFILES_REPO/archive"
  mv "$DOTFILES_REPO/config/git" "$DOTFILES_REPO/archive/git"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/git"
  # A link to something else stays.
  ln -s /somewhere/else "$FAKE_HOME/.config/git"
  dotyard unlink git
  assert_same_text "/somewhere/else" "$(readlink "$FAKE_HOME/.config/git")"
}

@test "archive refuses files whose changes git skips" {
  dotyard link fd
  git -C "$DOTFILES_REPO" update-index --skip-worktree config/fd/ignore
  assert_archive_refused "config/fd/ignore (git skips changes" fd
  git -C "$DOTFILES_REPO" update-index --no-skip-worktree --assume-unchanged config/fd/ignore
  assert_archive_refused "config/fd/ignore (git skips changes" fd
}

@test "archive refuses a git repo inside the tool's folder" {
  dotyard link fd
  git init --quiet --template= "$DOTFILES_REPO/config/fd/plugin"
  touch "$DOTFILES_REPO/config/fd/plugin/file"
  git -C "$DOTFILES_REPO/config/fd/plugin" add file
  commit_in_repo "$DOTFILES_REPO/config/fd/plugin" "feat: a plugin"
  assert_archive_refused "config/fd/plugin (a git repo of its own)" fd
}

@test "archive refuses links that would break, and leaves the others" {
  dotyard link fd
  local tool_folder="$DOTFILES_REPO/config/fd"
  # These still work from archive/fd.
  ln -s ignore "$tool_folder/good-1"
  ln -s ../../config/git/ignore "$tool_folder/good-2"
  ln -s "$DOTFILES_REPO/config/git" "$tool_folder/good-3"
  ln -s /etc/passwd "$tool_folder/good-4"
  # These don't.
  ln -s ../git/ignore "$tool_folder/bad-1"
  ln -s "$tool_folder/ignore" "$tool_folder/bad-2"
  ln -s ../fd/ignore "$DOTFILES_REPO/config/git/bad-3"
  assert_archive_refused "config/fd/bad-1 (a link to config/git/ignore)" fd
  assert_contains "$stderr" "config/fd/bad-2 (a link to config/fd/ignore)"
  assert_contains "$stderr" "config/git/bad-3 (a link to config/fd/ignore)"
  assert_not_contains "$stderr" "good-"
  rm "$tool_folder/"bad-* "$DOTFILES_REPO/config/git/bad-3"
  run --separate-stderr dotyard archive --force fd
  assert_exit_code 0
  cat "$DOTFILES_REPO/archive/fd/"good-[124] >/dev/null
  ls "$DOTFILES_REPO/archive/fd/good-3/" >/dev/null
}
