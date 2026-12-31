#!/usr/bin/env bats
#
# Configs with op:// references, which dotyard fills in from 1Password. The op
# command is a pretend one. ~/.config/git/ignore is the file with a secret.

load ../fake-machine

setup() {
  create_fake_machine
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  SECRET_FILE="$FAKE_HOME/.config/git/ignore"
  # As after a yes in an earlier run. password-manager.bats tests that question.
  mkdir -p "$FAKE_HOME/.local/state/dotyard"
  echo "op://vault/item/field -> ~/.config/git/ignore" >"$FAKE_HOME/.local/state/dotyard/used-secrets"
}

# Makes a file of the user's own where the filled-in file has to go.
create_own_file() {
  mkdir -p "$(dirname "$SECRET_FILE")"
  echo "my own" >"$SECRET_FILE"
}

@test "link fills in the file, and unlink removes it" {
  dotyard link git
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  local files_before
  files_before="$(describe_home_and_repo)"
  dotyard link git
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  dotyard unlink git
  assert_nothing_at "$SECRET_FILE"
}

@test "a real file, no terminal to ask on: leaves it alone" {
  create_own_file
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_file_text "$SECRET_FILE" "my own"
}

@test "a real file, answer yes: keeps it as .bak, and unlink puts it back" {
  skip_without_terminal_support
  create_own_file
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$SECRET_FILE.bak" "my own"
  dotyard unlink git
  assert_file_text "$SECRET_FILE" "my own"
}

@test "unlink leaves a real file alone" {
  create_own_file
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "left it alone"
  assert_file_text "$SECRET_FILE" "my own"
}

@test "a dry run with a real file in the way changes nothing" {
  create_own_file
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run git
  assert_contains "$output" "would ask"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a backup that fails leaves the real file alone" {
  skip_without_terminal_support
  create_own_file
  # A pretend mv that can't make a backup.
  printf '#!/bin/sh\ncase "$*" in *.bak) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  run dotyard_with_answer y link git
  assert_exit_code 1
  assert_contains "$output" "couldn't back up"
  assert_file_text "$SECRET_FILE" "my own"
}

# Makes a link of the user's own where the filled-in file has to go.
create_own_link() {
  mkdir -p "$(dirname "$SECRET_FILE")"
  echo "my own" >"$FAKE_HOME/synced-file"
  ln -s "$FAKE_HOME/synced-file" "$SECRET_FILE"
}

@test "a link of your own, no terminal to ask on: leaves it alone" {
  create_own_link
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "a broken link of your own, no terminal to ask on: leaves it alone" {
  create_own_link
  rm "$FAKE_HOME/synced-file"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "a link of your own, answer yes: replaces only the link" {
  skip_without_terminal_support
  create_own_link
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_contains "$output" "Replace it?"
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$FAKE_HOME/synced-file" "my own"
}

@test "unlink leaves a link of your own alone" {
  create_own_link
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "left it alone"
  assert_same_text "$FAKE_HOME/synced-file" "$(readlink "$SECRET_FILE")"
}

@test "an old link to the repo is replaced without asking" {
  mkdir -p "$(dirname "$SECRET_FILE")"
  ln -s "$DOTFILES_REPO/config/git/ignore" "$SECRET_FILE"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
  assert_file_text "$DOTFILES_REPO/config/git/ignore" "value: op://vault/item/field"
}

# Checks that link fails, that the user's file is still there, and that no file with
# a secret stays behind.
assert_link_keeps_own_file() {
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't write ~/.config/git/ignore"
  assert_file_text "$SECRET_FILE" "my own"
  assert_same_text "ignore" "$(ls -A "$(dirname "$SECRET_FILE")")"
}

@test "a filled-in file that can't be moved to its place leaves the old one" {
  create_own_file
  printf '#!/bin/sh\ncase "$*" in *.full*) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  assert_link_keeps_own_file
}

@test "a filled-in file that can't be written leaves the old one" {
  create_own_file
  # A pretend cat that stops halfway, as on a full disk.
  printf '#!/bin/sh\ncase "$*" in *.dotyard-inject*) echo half; exit 1 ;; esac\nexec /bin/cat "$@"\n' >"$FAKE_MACHINE/commands/cat"
  chmod 755 "$FAKE_MACHINE/commands/cat"
  assert_link_keeps_own_file
}

@test "Ctrl-C while 1Password fills in a file leaves nothing behind" {
  skip_without_terminal_support
  create_own_file
  rm "$FAKE_MACHINE/commands/op"
  # A pretend op that writes a secret and then presses Ctrl-C.
  printf '#!/bin/sh\n[ "$1" = inject ] || exit 0\necho pretend-secret >"$6"\nkill -INT 0\nsleep 5\n' >"$FAKE_MACHINE/commands/op"
  chmod 755 "$FAKE_MACHINE/commands/op"
  run dotyard_with_answer "" link --force git
  assert_exit_code 130
  assert_file_text "$SECRET_FILE" "my own"
  assert_same_text "ignore" "$(ls -A "$(dirname "$SECRET_FILE")")"
}

@test "nobody else can read a file with a secret while it is written" {
  # A pretend cat that notes the rights of the new file while it writes in it.
  printf '#!/bin/sh\ncase "$1" in *.dotyard-inject*) ls -l "$1.full" >"%s" ;; esac\nexec /bin/cat "$@"\n' \
    "$FAKE_MACHINE/rights-while-writing" >"$FAKE_MACHINE/commands/cat"
  chmod 755 "$FAKE_MACHINE/commands/cat"
  dotyard link git
  assert_same_text "-rw-------" "$(cut -c1-10 "$FAKE_MACHINE/rights-while-writing")"
  assert_same_text "-rw-------" "$(ls -l "$SECRET_FILE" | cut -c1-10)"
}

@test "a temporary file with a secret that can't be deleted is named" {
  printf '#!/bin/sh\ncase "$*" in *.dotyard-inject*) exit 1 ;; esac\nexec /bin/rm "$@"\n' >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't delete ~/.config/git/.dotyard-inject."
  assert_contains "$(cat "$SECRET_FILE")" "value: pretend-secret"
}

# ─── A folder that is linked as a whole ─────────────────────────────────

# Makes a tool without a manifest, with a reference to a secret in one of its files.
create_tool_with_secret_in_folder() {
  mkdir -p "$DOTFILES_REPO/config/my-tool/themes"
  echo "token = {{ op://vault/item/field }} # beside-the-secret" >"$DOTFILES_REPO/config/my-tool/config"
  echo "blue" >"$DOTFILES_REPO/config/my-tool/themes/sea"
}

@test "a secret in a folder that is linked as a whole: link and doctor say what to do, and that works" {
  local arguments
  create_tool_with_secret_in_folder
  run --separate-stderr dotyard link my-tool
  assert_exit_code 0
  assert_contains "$stderr" "[WARN] my-tool: secrets aren't filled in, because the whole folder is linked: config/my-tool/config."
  assert_contains "$stderr" "[[my-tool.link]]"
  assert_contains "$stderr" "\"config = ~/.config/my-tool/config\", then run: dotyard link my-tool"
  assert_not_contains "$output$stderr" "beside-the-secret"
  assert_not_contains "$output$stderr" "vault"
  for arguments in "doctor" "doctor my-tool"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_contains "$stderr" "[ERROR] my-tool: secrets aren't filled in, because the whole folder is linked: config/my-tool/config."
    assert_not_contains "$output$stderr" "beside-the-secret"
    assert_not_contains "$output" "all checks passed"
  done

  # What the message says.
  printf '%s\n' "" "[[my-tool.link]]" "config = ~/.config/my-tool/config" \
    "themes = ~/.config/my-tool/themes" >>"$DOTYARD_CONFIG_FILE"
  # --force: without a terminal, link gets no new secrets.
  run --separate-stderr dotyard link --force my-tool
  assert_exit_code 0
  assert_not_contains "$stderr" "aren't filled in"
  assert_contains "$(cat "$FAKE_HOME/.config/my-tool/config")" "token = {{ pretend-secret }}"
  assert_linked_to_repo "$FAKE_HOME/.config/my-tool/themes" my-tool/themes
  assert_contains "$(cat "$DOTFILES_REPO/config/my-tool/config")" "op://vault/item/field"
  run --separate-stderr dotyard doctor my-tool
  assert_exit_code 0
}

@test "a linked subfolder and a shared folder: what the messages say works" {
  local files_before arguments remove_command
  create_tool_with_secret_in_folder
  echo "color = {{ op://vault/item/field }}" >"$DOTFILES_REPO/config/my-tool/themes/sea"
  mkdir -p "$DOTFILES_REPO/config/shell/parts/deep"
  echo "token = {{op://vault/item/field}}" >"$DOTFILES_REPO/config/shell/parts/deep/env"
  echo "plain" >"$DOTFILES_REPO/config/shell/parts/plain"
  printf '%s\n' "[[tools]]" git my-tool "[[my-tool.link]]" "themes = ~/.my-tool/my themes" "../shell/parts = ~/.parts" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link my-tool
  assert_contains "$stderr" "\"themes/sea = ~/.my-tool/my themes/sea\""
  assert_contains "$stderr" "\"../shell/parts/deep/env = ~/.parts/deep/env\""

  printf '%s\n' "[[tools]]" git my-tool "[[my-tool.link]]" "themes/sea = ~/.my-tool/my themes/sea" \
    "../shell/parts/deep/env = ~/.parts/deep/env" "../shell/parts/plain = ~/.parts/plain" >"$DOTYARD_CONFIG_FILE"
  files_before="$(describe_home_and_repo)"
  for arguments in "link --dry-run my-tool" "link --force my-tool" "doctor my-tool" "doctor"; do
    # shellcheck disable=SC2086  # one argument for each word
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_contains "$stderr" "[ERROR] my-tool: ~/.my-tool/my themes is still a link to config/my-tool/themes in your repo. Remove that link and link again with: rm ~/.my-tool/my\\ themes && dotyard link my-tool"
    assert_contains "$stderr" "[ERROR] my-tool: ~/.parts is still a link to config/shell/parts in your repo. Remove that link and link again with: rm ~/.parts && dotyard link my-tool"
    assert_not_contains "$stderr" "to choose what happens with it"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done

  # The rm commands from the messages. The link after them needs --force here, because there
  # is no terminal to ask on.
  while IFS= read -r remove_command; do
    HOME="$FAKE_HOME" bash -c "$remove_command"
  done < <(sed -n 's/.*link again with: \(rm .*\) && dotyard link .*/\1/p' <<<"$stderr")
  assert_nothing_at "$FAKE_HOME/.my-tool/my themes"
  assert_nothing_at "$FAKE_HOME/.parts"
  run --separate-stderr dotyard link --force my-tool
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_HOME/.my-tool/my themes/sea")" "color = {{ pretend-secret }}"
  assert_contains "$(cat "$FAKE_HOME/.parts/deep/env")" "token = {{pretend-secret}}"
  assert_linked_to_repo "$FAKE_HOME/.parts/plain" shell/parts/plain
  assert_file_text "$DOTFILES_REPO/config/my-tool/themes/sea" "color = {{ op://vault/item/field }}"
  assert_file_text "$DOTFILES_REPO/config/shell/parts/deep/env" "token = {{op://vault/item/field}}"
  run --separate-stderr dotyard doctor my-tool
  assert_exit_code 0
}

# Checks that doctor and link leave the home folder and the repo as they are. The output of
# link stays in $stderr. git has to be in dotyard.conf, because link adds it.
#   $1: the tool
#   $2: the exit code that link has to give
assert_link_changes_nothing() {
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard doctor "$1"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  run --separate-stderr dotyard link --force "$1"
  assert_exit_code "$2"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a link that git tracks in the repo stays, and the message names the link outside the repo" {
  mkdir -p "$DOTFILES_REPO/config/tool-a" "$DOTFILES_REPO/config/tool-b" "$DOTFILES_REPO/config/shared/snip"
  ln -s ../shared/snip "$DOTFILES_REPO/config/tool-a/snip"
  echo "plain" >"$DOTFILES_REPO/config/shared/snip/x"
  printf '%s\n' "[[tools]]" git tool-a tool-b "[[tool-b.link]]" "../shared/snip/x = ~/.config/tool-a/snip/x" >"$DOTYARD_CONFIG_FILE"
  dotyard link tool-a
  assert_link_changes_nothing tool-b 0
  # The file can't be unlinked by itself.
  run --separate-stderr dotyard unlink tool-b
  assert_same_text "../shared/snip" "$(readlink "$DOTFILES_REPO/config/tool-a/snip")"

  echo "token = {{ op://vault/item/field }}" >"$DOTFILES_REPO/config/shared/snip/x"
  assert_link_changes_nothing tool-b 1
  assert_contains "$stderr" "tool-b: ~/.config/tool-a is still a link to config/tool-a in your repo. tool-a still links that whole folder: under [[tool-a.link]] in dotyard.conf, put a line for each file you need in place of the whole folder. Remove that link and link again with: rm ~/.config/tool-a && dotyard link tool-b tool-a"
}

@test "a shared folder link that another tool needs stays, and the message has that tool too" {
  mkdir -p "$DOTFILES_REPO/config/shared" "$DOTFILES_REPO/config/tool-a" "$DOTFILES_REPO/config/tool-b"
  echo "plain" >"$DOTFILES_REPO/config/shared/a"
  echo "plain" >"$DOTFILES_REPO/config/shared/b"
  ln -s "$DOTFILES_REPO/config/shared" "$FAKE_HOME/.together"
  printf '%s\n' "[[tools]]" git tool-a tool-b "[[tool-a.link]]" "../shared/a = ~/.together/a" \
    "[[tool-b.link]]" "../shared/b = ~/.together/b" >"$DOTYARD_CONFIG_FILE"
  assert_link_changes_nothing tool-a 0

  echo "token = {{ op://vault/item/field }}" >"$DOTFILES_REPO/config/shared/a"
  assert_link_changes_nothing tool-a 1
  assert_contains "$stderr" "tool-a: ~/.together is still a link to config/shared in your repo. Remove that link and link again with: rm ~/.together && dotyard link tool-a tool-b"
}

@test "a ~/.config that is a link into the repo stays, and no message says to remove it" {
  mkdir -p "$DOTFILES_REPO/config/home" "$DOTFILES_REPO/config/tool-a"
  printf '%s\n' "[[tools]]" git tool-a "[[tool-a.link]]" "../home/dotconfig/foo/f = ~/.config/foo/f" >"$DOTYARD_CONFIG_FILE"
  mv "$FAKE_HOME/.config" "$DOTFILES_REPO/config/home/dotconfig"
  ln -s "$DOTFILES_REPO/config/home/dotconfig" "$FAKE_HOME/.config"
  mkdir "$DOTFILES_REPO/config/home/dotconfig/foo"
  echo "plain" >"$DOTFILES_REPO/config/home/dotconfig/foo/f"
  assert_link_changes_nothing tool-a 0

  echo "token = {{ op://vault/item/field }}" >"$DOTFILES_REPO/config/home/dotconfig/foo/f"
  assert_link_changes_nothing tool-a 1
  assert_contains "$stderr" "tool-a: ~/.config/foo/f is inside the repo; not writing secrets there"
  assert_not_contains "$stderr" "rm ~"
}

@test "a folder link that isn't dotyard's old one stays" {
  create_tool_with_secret_in_folder
  mkdir -p "$DOTFILES_REPO/config/other-tool" "$FAKE_HOME/own"
  # A link of the user's own, to another place in the repo and to a place outside it.
  local link_target
  for link_target in "$DOTFILES_REPO/config/other-tool" "$FAKE_HOME/own"; do
    printf '%s\n' "[[my-tool.link]]" "themes/sea = ~/.themes/sea" >"$DOTYARD_CONFIG_FILE"
    ln -s "$link_target" "$FAKE_HOME/.themes"
    run --separate-stderr dotyard link my-tool
    assert_same_text "$link_target" "$(readlink "$FAKE_HOME/.themes")"
    rm "$FAKE_HOME/.themes"
  done
  # A folder that another tool still links as a whole.
  printf '%s\n' "[[tools]]" other-tool "[[other-tool.link]]" "../my-tool/themes = ~/.themes" >"$DOTYARD_CONFIG_FILE"
  dotyard link other-tool
  printf '%s\n' "[[my-tool.link]]" "themes/sea = ~/.themes/sea" >>"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard link my-tool
  assert_linked_to_repo "$FAKE_HOME/.themes" my-tool/themes
}

@test "after the whole folder became single links, unlink and wipe name its backup" {
  local backup="$FAKE_HOME/.config/my-tool.bak"
  create_tool_with_secret_in_folder
  mkdir "$backup"
  echo "my own" >"$backup/config"
  dotyard link my-tool
  printf '%s\n' "" "[[my-tool.link]]" "themes = ~/.config/my-tool/themes" >>"$DOTYARD_CONFIG_FILE"
  dotyard link my-tool
  if [[ $(uname -s) != Darwin ]]; then
    run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
    assert_exit_code 0
    assert_contains "$output" "from before dotyard, and they stay: ~/.config/my-tool.bak"
    dotyard link my-tool
  fi
  run --separate-stderr dotyard unlink my-tool
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "there is also a ~/.config/my-tool.bak; keep the one you want" <<<"$stderr")"
  assert_file_text "$backup/config" "my own"
}

@test "add warns about a secret in the folder of each tool that it links" {
  mkdir -p "$FAKE_HOME/.config/tool-a" "$FAKE_HOME/.config/tool-b"
  echo "a = {{ op://vault/item/field }}" >"$FAKE_HOME/.config/tool-a/config"
  echo "b = {{ op://vault/item/field }}" >"$FAKE_HOME/.config/tool-b/config"
  run --separate-stderr dotyard add tool-a tool-b
  assert_exit_code 0
  assert_contains "$stderr" "linked: config/tool-a/config."
  assert_contains "$stderr" "linked: config/tool-b/config."
}

@test "a linked folder without a secret to fill in gives no warning" {
  mkdir -p "$DOTFILES_REPO/config/my-tool/cache"
  # A script that gets the secret itself, a web address, a name that only looks like a
  # reference, a binary file, and a file that git ignores.
  printf '%s\n' 'token="$(op read "op://vault/item/field")"' "see desktop-op://vault/item/field" "op:// and secret://" >"$DOTFILES_REPO/config/my-tool/config"
  printf 'a\0b {{ op://vault/item/field }}\n' >"$DOTFILES_REPO/config/my-tool/binary"
  echo "{{ op://vault/item/field }}" >"$DOTFILES_REPO/config/my-tool/cache/page"
  echo "config/my-tool/cache/" >"$DOTFILES_REPO/.gitignore"
  run --separate-stderr dotyard link my-tool
  assert_exit_code 0
  assert_not_contains "$stderr" "filled in"
  run --separate-stderr dotyard doctor my-tool
  assert_exit_code 0
}
