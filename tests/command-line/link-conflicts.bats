#!/usr/bin/env bats
#
# What dotyard link does with something that is already in the way. One test
# for every row of the table in docs/plan.md, "Conflicts when linking", and
# for --force. The git tool is used because git is really installed.

load ../fake-machine

setup() {
  create_fake_machine
}

@test "nothing in the way: links it and adds the tool to dotyard.conf" {
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_linked_to_repo "$FAKE_HOME/.config/git/ignore" git/ignore
  assert_same_text "git" "$(tools_in_config tools)"
  assert_repo_unchanged
}

@test "already our link: says so and changes nothing" {
  dotyard link git
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link git -v
  assert_exit_code 0
  assert_contains "$output" "already linked"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a real file, answer yes: keeps it as .bak and links" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}

@test "a real file, answer no: leaves it alone" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  run dotyard_with_answer n link git
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
}

@test "a real file, no terminal to ask on: leaves it alone" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
}

@test "a real file and an older .bak: leaves both alone" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  echo "older" >"$FAKE_HOME/.gitconfig.bak"
  run dotyard_with_answer y link git
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "older"
}

@test "a real folder, answer yes: keeps it as .bak and links" {
  skip_without_terminal_support
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  run dotyard_with_answer y link fd
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "a real folder, no terminal to ask on: leaves it alone" {
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own" >"$FAKE_HOME/.config/fd/ignore"
  run --separate-stderr dotyard link fd
  assert_exit_code 1
  assert_contains "$stderr" "real folder"
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
}

@test "a link to somewhere else, answer yes: replaces it" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/other-gitconfig"
  ln -s "$FAKE_HOME/other-gitconfig" "$FAKE_HOME/.gitconfig"
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  # Only the link is replaced, not the file it pointed to.
  assert_file_text "$FAKE_HOME/other-gitconfig" "my own"
}

@test "a link to somewhere else, no terminal to ask on: leaves it alone" {
  ln -s /somewhere/else "$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_same_text "/somewhere/else" "$(readlink "$FAKE_HOME/.gitconfig")"
}

@test "--force replaces a file and a link without a backup, and keeps a folder as .bak" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own too" >"$FAKE_HOME/.config/fd/ignore"
  ln -s /somewhere/else "$FAKE_HOME/.config/starship.toml"
  run --separate-stderr dotyard link --force git fd starship
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_linked_to_repo "$FAKE_HOME/.config/starship.toml" starship/starship.toml
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own too"
  assert_repo_unchanged
}

@test "--force never replaces a file of the repo, reached through a linked folder" {
  # ~/.config/git/ignore is really the repo's config/fd/ignore here.
  ln -s "$DOTFILES_REPO/config/fd" "$FAKE_HOME/.config/git"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "inside the repo"
  assert_repo_unchanged
}

@test "a repo without themes links without a theme warning" {
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_not_contains "$stderr" "theme"
}

@test "without a theme setting no theme is picked, with one it is applied" {
  local theme_folder="$DOTFILES_REPO/config/omarchy/themes/test-theme"
  local current_theme_file="$FAKE_HOME/.local/state/omarchy/current/theme.name"
  mkdir -p "$theme_folder" "$DOTFILES_REPO/config/theme/templates"
  echo 'background = "#000000"' >"$theme_folder/colors.toml"
  touch "$DOTFILES_REPO/config/theme/tools"
  dotyard link git
  assert_nothing_at "$current_theme_file"
  sed -e 's/^# theme = .*/theme = test-theme/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  dotyard link git
  assert_file_text "$current_theme_file" "test-theme"
}

@test "APT_UPDATED in the environment doesn't skip refreshing apt's lists" {
  skip_on_macos
  EXTRA_ENVIRONMENT=(APT_UPDATED=true)
  dotyard link fd
  assert_contains "$(cat "$COMMAND_LOG")" " update"
}

# Puts a pretend ln on the fake machine that can't make a link.
make_ln_fail() {
  printf '#!/bin/sh\necho "ln: Permission denied" >&2\nexit 1\n' >"$FAKE_MACHINE/commands/ln"
  chmod 755 "$FAKE_MACHINE/commands/ln"
}

@test "a link that can't be made is a failure" {
  make_ln_fail
  run --separate-stderr dotyard link git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't link ~/.gitconfig"
  assert_not_contains "$output" "linked ~/.gitconfig"
}

@test "a real file is put back when the link can't be made" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  make_ln_fail
  run dotyard_with_answer y link git
  assert_exit_code 1
  assert_contains "$output" "put back what was at ~/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
}

# With --force too, nothing goes before the link is there. ~/.gitconfig is a file,
# and ~/.config/git/ignore a folder here.
@test "--force puts a file and a folder back when the link can't be made" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  mkdir -p "$FAKE_HOME/.config/git/ignore"
  echo "my own too" >"$FAKE_HOME/.config/git/ignore/file"
  make_ln_fail
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_file_text "$FAKE_HOME/.config/git/ignore/file" "my own too"
  assert_same_text "" "$(find "$FAKE_HOME" -name "*.dotyard-*")"
}

@test "Ctrl-C while --force makes a link puts the file back" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  # A pretend ln that presses Ctrl-C: the signal goes to everything that runs on
  # this terminal, which is one that dotyard_with_answer made.
  printf '#!/bin/sh\nkill -INT 0\nsleep 5\n' >"$FAKE_MACHINE/commands/ln"
  chmod 755 "$FAKE_MACHINE/commands/ln"
  run dotyard_with_answer "" link --force git
  assert_exit_code 130
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_same_text "" "$(find "$FAKE_HOME" -name "*.dotyard-*")"
}

@test "a file that can't be put back is named" {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  # A pretend ln that makes something else there, and then fails.
  printf '#!/bin/sh\nfor path in "$@"; do :; done\necho other >"$path"\nexit 1\n' >"$FAKE_MACHINE/commands/ln"
  chmod 755 "$FAKE_MACHINE/commands/ln"
  run --separate-stderr dotyard link --force git
  assert_exit_code 1
  assert_contains "$stderr" "what was there is now at ~/.gitconfig.dotyard-"
  assert_file_text "$FAKE_HOME"/.gitconfig.dotyard-* "my own"
}

# Runs dotyard on a terminal, answers y, and closes its output between moving the
# user's file away and making the link, as "| head" can do.
# Arguments: the ones for dotyard. Sets status and output.
run_and_close_output_after_move() {
  local command_line
  # This one reads until dotyard starts the move, and then closes the pipe.
  cat >"$FAKE_MACHINE/read-until-move" <<'EOF'
#!/bin/sh
while read -r line; do
  case "$line" in *"running: mv"*) break ;; esac
done
exec <&-
touch "$(dirname "$0")/output-is-closed"
EOF
  # A pretend mv that waits for that. It gives up after 10 seconds.
  cat >"$FAKE_MACHINE/commands/mv" <<'EOF'
#!/bin/sh
/bin/mv "$@" || exit 1
tries=0
while [ ! -e "$(dirname "$0")/../output-is-closed" ] && [ "$tries" -lt 100 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
EOF
  chmod 755 "$FAKE_MACHINE/read-until-move" "$FAKE_MACHINE/commands/mv"
  command_line="$(printf '%q ' env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" \
    DOTYARD_REPO="$DOTFILES_REPO" TERM=dumb LANG=C "$TEST_BASH" "$DOTYARD_PROGRAM" "$@")"
  command_line="{ $command_line; echo \$? >'$FAKE_MACHINE/exit-code'; } | '$FAKE_MACHINE/read-until-move'"
  output="$(echo y | script -q -e -c "$command_line" /dev/null)" || true
  status="$(cat "$FAKE_MACHINE/exit-code")"
}

@test "closed output while --force makes a link puts the file back" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  run_and_close_output_after_move link --force git
  assert_exit_code 141
  assert_contains "$output" "put back what was at ~/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_same_text "" "$(find "$FAKE_HOME" -name "*.dotyard-*")"
}

@test "closed output after the backup of a file puts the file back" {
  skip_without_terminal_support
  echo "my own" >"$FAKE_HOME/.gitconfig"
  run_and_close_output_after_move link git
  assert_exit_code 141
  assert_contains "$output" "put back what was at ~/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
}

@test "link never replaces a folder that has the dotfiles repo in it" {
  mkdir "$FAKE_HOME/.config/fd"
  mv "$DOTFILES_REPO" "$FAKE_HOME/.config/fd/my-dotfiles"
  # The path of the repo goes through a link here, so only its real path shows it.
  ln -s "$FAKE_HOME/.config/fd/my-dotfiles" "$DOTFILES_REPO"
  run --separate-stderr dotyard link --force fd
  assert_exit_code 1
  assert_contains "$stderr" "your dotfiles repo is in ~/.config/fd"
  assert_repo_unchanged
  # Without --force it doesn't tell the user to use --force.
  run --separate-stderr dotyard link fd
  assert_exit_code 1
  assert_not_contains "$stderr" "--force"
}
