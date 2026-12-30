#!/usr/bin/env bats
#
# The setup screen, which dotyard alone opens: choosing tools with a pretend gum and
# with numbered lists, the summary and its question, the progress, and leaving.
#
# The test dotfiles repo has the tools fd, git and starship, in that order. git is
# always installed, so it is on from the start. The screens are: the tools, the
# required tools and the login shell, where Enter keeps bash.

load ../fake-machine

setup() {
  skip_without_terminal_support
  create_fake_machine
}

# Puts the pretend gum on the fake machine.
# Arguments: what the user does on each screen. See tests/fake-commands/gum.
use_pretend_gum() {
  ln -s "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "$@" >"$FAKE_MACHINE/gum-answers"
}

# Runs the user's own package manager to remove fd, without dotyard.
remove_fd_without_dotyard() {
  "$FAKE_MACHINE/commands/apt" -o none remove -y fd-find
}

# Checks a line of the summary. Argument 1: what will be done. Argument 2: for what.
assert_in_summary() {
  assert_contains "$output" "$(printf '  %-24s %s' "$1:" "$2")"
}

# Fails when the last run changed a file, asked for the sudo password, or called the
# package manager to install or remove something.
# Argument 1: describe_home_and_repo from before the run.
assert_nothing_changed() {
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo -v"
  assert_same_text "$1" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
  assert_not_contains "$(cat "$COMMAND_LOG")" " remove "
}

@test "with gum: installs what is picked, after one yes" {
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "This will happen:"
  assert_in_summary "install" "fd"
  assert_contains "$output" "[1/2] fd: installed and linked"
  assert_contains "$output" "set up: fd, git"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
  assert_same_text "fd git" "$(tools_in_config tools)"
  # Enter on the list of required tools, with nothing checked, picks none.
  assert_same_text "" "$(tools_in_config required)"
}

@test "with gum: the list can be filtered, shows the state, and has the used tools ticked" {
  use_pretend_gum "leave"
  run dotyard_with_answer ""
  assert_exit_code 0
  local gum_calls
  gum_calls="$(cat "$FAKE_MACHINE/gum-log")"
  assert_contains "$gum_calls" "gum filter --no-limit"
  assert_contains "$gum_calls" "--selected git       installed -- "
  assert_contains "$gum_calls" "fd        not installed"
}

@test "with an old gum: a list without a filter, with the used tools ticked" {
  touch "$FAKE_MACHINE/gum-is-old"
  use_pretend_gum "leave"
  run dotyard_with_answer ""
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "gum choose --no-limit"
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--selected git       installed -- "
}

@test "with gum: a tool that is switched off is removed" {
  dotyard link fd
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_in_summary "unlink and remove" "fd"
  assert_contains "$output" "unlinked: fd"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "without gum: numbers switch tools on" {
  # 1 = fd, Enter = done, Enter = none required, Enter = bash, y = go on.
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "[x] git"
  assert_contains "$output" "not installed"
  assert_contains "$output" "set up: fd, git"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
}

@test "answering no changes nothing, also on a new machine without dotyard.conf" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run dotyard_with_answer $'1\n\n\n\nn'
  assert_exit_code 0
  assert_contains "$output" "This will happen:"
  assert_contains "$output" "Nothing changed."
  assert_nothing_changed "$files_before"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
  # The list of installed tools, for the next run.
  assert_nothing_at "$FAKE_HOME/.local/state/dotyard/installed"
}

@test "answering no leaves dotyard.conf and the installed tools as they were" {
  dotyard link fd
  # Installed outside dotyard. Going on would add it to dotyard.conf.
  cp "$FAKE_MACHINE/installed-programs/fdfind" "$FAKE_MACHINE/installed-programs/starship"
  : >"$COMMAND_LOG"
  local files_before
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer n
  assert_exit_code 0
  assert_in_summary "unlink and remove" "fd"
  # dotyard didn't install it, so its package would stay.
  assert_in_summary "only unlink" "starship"
  assert_nothing_changed "$files_before"
}

@test "leaving gum on any list changes nothing" {
  local files_before
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "leave"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of required tools.
  printf '%s\n' "git fd" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of login shells.
  printf '%s\n' "git fd" "keep" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
}

@test "without gum: q or Escape leaves, and changes nothing" {
  local files_before leaving_answer
  files_before="$(describe_home_and_repo)"
  for leaving_answer in $'1\nq' $'1\n\nq' $'1\n\n\nq' $'1\n\e'; do
    run dotyard_with_answer "$leaving_answer"
    assert_exit_code 0
    assert_contains "$output" "Cancelled; nothing changed."
    assert_nothing_changed "$files_before"
  done
}

@test "a tool that fails doesn't stop the others, and is named at the end" {
  # A file where fd's config folder would have to go, and no to replacing it.
  echo "my own" >"$FAKE_HOME/.config/fd"
  use_pretend_gum "git starship fd" "keep" "keep"
  run dotyard_with_answer $'y\nn'
  assert_exit_code 1
  assert_contains "$output" "set up: git, starship"
  assert_contains "$output" "failed: fd"
  assert_file_text "$FAKE_HOME/.config/fd" "my own"
}

@test "progress is a bar on a terminal where it fits, and plain lines without colours" {
  use_pretend_gum "git fd" "keep" "keep"
  EXTRA_ENVIRONMENT=(TERM=xterm)
  run dotyard_with_answer "" --dry-run
  assert_exit_code 0
  # The carriage return and the code after it erase the bar before the result.
  assert_contains "$output" "[##########----------] 2/2 git ..."$'\r\e[K'"  [2/2] "

  # The line with the bar needs 36 characters.
  printf '%s\n' "git fd" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  EXTRA_ENVIRONMENT=(TERM=xterm COLUMNS=30)
  run dotyard_with_answer "" --dry-run
  assert_exit_code 0
  assert_contains "$output" "[2/2] git ..."
  assert_not_contains "$output" "[####"
  EXTRA_ENVIRONMENT=(TERM=xterm)

  printf '%s\n' "git fd" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer "" --dry-run --no-color
  assert_exit_code 0
  assert_contains "$output" "[2/2] git ..."
  assert_not_contains "$output" "[####"
}

@test "the summary names what goes off dotyard.conf, and only a yes takes it off" {
  dotyard link fd
  remove_fd_without_dotyard
  use_pretend_gum "keep" "keep" "keep"
  run dotyard_with_answer n
  assert_in_summary "take off dotyard.conf" "fd (not installed any more)"
  assert_same_text "fd git" "$(tools_in_config tools)"

  printf '%s\n' "keep" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "the summary names an old config, and only a yes takes it over" {
  mkdir "$FAKE_HOME/.config/dotfiles"
  printf '%s\n' "settings:" "  backup_suffix: .old" "tools: [fd]" >"$FAKE_HOME/.config/dotfiles/config.yml"
  use_pretend_gum "keep" "keep" "keep"
  run dotyard_with_answer n
  assert_in_summary "take over settings from" "~/.config/dotfiles/config.yml (0 required, 1 other tools)"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"

  printf '%s\n' "keep" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_same_text "fd git" "$(tools_in_config tools)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix = .old"
}

@test "the sudo password is asked once, before the work, and only when needed" {
  use_pretend_gum "git fd starship" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "fd, starship: packages or system files to change; sudo needs your password"
  assert_same_text 1 "$(grep -c "^sudo -v" "$COMMAND_LOG")"
  # "sudo -n" only looks whether a password is needed.
  assert_same_text "sudo -v" "$(grep "^sudo" "$COMMAND_LOG" | grep -v "^sudo -n" | head -n 1)"

  # Only a link to put back.
  : >"$COMMAND_LOG"
  rm "$FAKE_HOME/.config/fd"
  printf '%s\n' "keep" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_not_contains "$(cat "$COMMAND_LOG")" "sudo"
}

@test "nothing changes when sudo is refused" {
  local files_before
  files_before="$(describe_home_and_repo)"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 1
  assert_contains "$output" "sudo isn't installed or was refused; nothing changed"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
}

@test "Ctrl-C while a package is installed stops the run, and says what was finished" {
  printf '%s\n' "[[tools]]" "git" "[[git.package]]" "apt = git" "[[starship.package]]" "apt = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  use_pretend_gum "git fd starship" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "stopped by Ctrl-C; set up in this run: fd, git; not finished: starship"
  assert_same_text 1 "$(grep -c "stopped by Ctrl-C" <<<"$output")"
  assert_same_text "fd git" "$(tools_in_config tools)"
}

@test "Ctrl-C in a hook stops the run before the next tool" {
  mkdir "$FAKE_HOME/.config/dotyard/hooks"
  # 0 is everything on this terminal, which is what Ctrl-C reaches.
  echo 'kill -s INT 0' >"$FAKE_HOME/.config/dotyard/hooks/git.sh"
  chmod -R go-w "$FAKE_HOME/.config"
  use_pretend_gum "git fd starship" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "stopped by Ctrl-C; set up in this run: fd; not finished: git"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
}

@test "a gum that doesn't work is named, and the lists have numbers" {
  use_pretend_gum "broken"
  # 1 = fd, Enter = done, Enter = none required, Enter = bash, y = go on.
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "gum doesn't work here (exit code 2)"
  assert_contains "$output" "[x] git"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  # It isn't tried again for the next lists.
  assert_same_text 1 "$(grep -c "^gum" "$FAKE_MACHINE/gum-log")"
}

@test "the lists and the summary show on the terminal when the output goes to a file" {
  OUTPUT_FILE="$FAKE_MACHINE/output"
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "1) [ ] fd"
  assert_in_summary "install" "fd"
  assert_contains "$(cat "$OUTPUT_FILE")" "set up: fd, git"

  use_pretend_gum "leave"
  run dotyard_with_answer ""
  assert_exit_code 0
  assert_contains "$output" "(gum draws its list)"
}

@test "a settings folder that can't be written stops the run before the questions" {
  chmod 555 "$FAKE_HOME/.config/dotyard"
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 1
  assert_contains "$output" "can't write ~/.config/dotyard/dotyard.conf"
  assert_nothing_at "$FAKE_MACHINE/gum-log"
}
