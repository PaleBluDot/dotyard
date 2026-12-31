#!/usr/bin/env bats
#
# The setup screen, which dotyard alone opens: choosing tools with a pretend gum and
# with numbered lists, the summary and its question, the progress, and leaving.
#
# The test dotfiles repo has the tools fd, git and starship, in that order. git is
# always installed, so it is on from the start. The screens are: the tools, the
# required tools and the login shell, where Enter keeps bash. With a secret in a config of
# a picked tool, the password manager comes after that. This machine has no desktop, so
# there are no fonts. setup-steps.bats is about those two.

load ../fake-machine

setup() {
  skip_without_terminal_support
  create_fake_machine
}

# Puts the pretend gum on the fake machine, and gives the terminal a type that can
# draw.
# Arguments: what the user does on each screen. See tests/fake-commands/gum.
use_pretend_gum() {
  EXTRA_ENVIRONMENT=(TERM=xterm)
  ln -s "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "$@" >"$FAKE_MACHINE/gum-answers"
}

# Runs the user's own package manager to remove fd, without dotyard.
remove_fd_without_dotyard() {
  "$FAKE_MACHINE/commands/apt" -o none remove -y fd-find
}

# Installs starship as the user would, without dotyard.
install_starship_without_dotyard() {
  cp "$FAKE_MACHINE/installed-programs/fdfind" "$FAKE_MACHINE/installed-programs/starship"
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
  assert_exit_code 130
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
  assert_exit_code 130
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
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
  # The list of installed tools, for the next run.
  assert_nothing_at "$FAKE_HOME/.local/state/dotyard/installed"
}

@test "answering no leaves dotyard.conf and the installed tools as they were" {
  dotyard link fd
  # Installed outside dotyard. Going on would add it to dotyard.conf.
  install_starship_without_dotyard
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

@test "Ctrl-C on any gum list changes nothing, and gives exit code 130" {
  local files_before
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "leave"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of required tools.
  printf '%s\n' "git fd" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # On the list of login shells.
  printf '%s\n' "git fd" "keep" "leave" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"

  # Escape is the same as q in a numbered list.
  printf '%s\n' "escape" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
}

@test "Ctrl-C in the gum list of unlink changes nothing, and gives exit code 130" {
  dotyard link fd
  use_pretend_gum "leave"
  run dotyard_with_answer "" unlink
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_same_text 1 "$(grep -c "Cancelled" <<<"$output")"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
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
  # A file where fd's config folder would have to go, and an older backup of it.
  echo "my own" >"$FAKE_HOME/.config/fd"
  echo "older" >"$FAKE_HOME/.config/fd.bak"
  use_pretend_gum "git starship fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 1
  assert_contains "$output" "  in the way, so not linked:"
  assert_contains "$output" "    ~/.config/fd (an old fd.bak is there too)"
  assert_file_text "$FAKE_HOME/.config/fd.bak" "older"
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
  assert_contains "$output" "run dotyard setup again and switch these off: fd"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" " install "
}

@test "Ctrl-C while a package is installed stops the run, and says what was finished" {
  printf '%s\n' "[[tools]]" "git" "[[git.package]]" "apt = git" "[[starship.package]]" "apt = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  use_pretend_gum "git fd starship" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "stopped by Ctrl-C; set up in this run: nothing; not finished: fd (installed, but not linked yet), the packages of starship"
  assert_same_text 1 "$(grep -c "stopped by Ctrl-C" <<<"$output")"
  # Not git: it is in dotyard.conf already.
  assert_contains "$output" "To go on, run dotyard setup and pick the rest again: fd, starship"
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "Ctrl-C during the work names only the choices that are forgotten" {
  dotyard link fd
  printf '%s\n' "[[tools]]" "fd" "git" "starship" "[[starship.package]]" "apt = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  # Required tools go first, so fd and git aren't reached.
  use_pretend_gum "git starship" "starship" "keep"
  run dotyard_with_answer y
  assert_exit_code 130
  # Not git: it is in dotyard.conf already, so it comes back by itself.
  assert_contains "$output" "pick the rest again: starship (required), fd (switch off)"$'\r'
}

@test "Ctrl-C before the login shell is saved names it too" {
  if ! grep -qx "$(command -v zsh)" /etc/shells; then
    skip "zsh isn't installed here"
  fi
  printf '%s\n' "[[tools]]" "git" "[[starship.package]]" "apt = ctrl-c-package" >"$DOTYARD_CONFIG_FILE"
  # Required tools go first, so git isn't reached. git is in dotyard.conf already.
  use_pretend_gum "git starship" "starship" "zsh"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "pick the rest again: starship (required), login shell zsh"$'\r'

  # Ctrl-C at the password that chsh asks for, after all tools.
  printf '#!/bin/sh\nkill -s INT 0\n' >"$FAKE_MACHINE/commands/chsh"
  chmod 755 "$FAKE_MACHINE/commands/chsh"
  printf '%s\n' "git" "keep" "zsh" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "pick the rest again: login shell zsh"$'\r'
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
  assert_contains "$output" "To go on, run dotyard setup and pick the rest again: git, starship"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
}

# Writes a hook for a tool that is nothing but a hook, and adds the tool to dotyard.conf.
# It runs after all tools. Arguments: its lines.
create_last_hook() {
  local hooks_folder="$FAKE_HOME/.config/dotyard/hooks"
  mkdir "$hooks_folder"
  printf '%s\n' '# run: last' "$@" >"$hooks_folder/a-last.sh"
  chmod 755 "$FAKE_HOME/.config" "$FAKE_HOME/.config/dotyard" "$hooks_folder" "$hooks_folder/a-last.sh"
  printf '%s\n' '[[tools]]' a-last >"$DOTYARD_CONFIG_FILE"
}

@test "a hook with run: last runs after the tools of the setup screen" {
  create_last_hook '[[ -L $HOME/.config/fd ]] && touch "$HOME/fd-was-linked"' 'echo "hook ran"'
  use_pretend_gum "a-last fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "a-last: its hook runs at the end"
  assert_contains "$output" "set up: fd, a-last (its hook)"
  assert_not_contains "$output" "already"
  assert_file_text "$FAKE_HOME/fd-was-linked" ""
}

@test "a hook with run: last that had nothing to do counts once as already right" {
  create_last_hook 'true'
  use_pretend_gum "a-last fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "set up: fd"$'\r'
  assert_contains "$output" "already right: 1"$'\r'
}

@test "Ctrl-C in a hook with run: last says that the choices are saved" {
  create_last_hook 'kill -s INT 0'
  use_pretend_gum "a-last fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 130
  assert_contains "$output" "Your choices are saved. To go on, run: dotyard link"
  assert_not_contains "$output" "pick the rest again"
  assert_contains "$(tools_in_config tools)" "fd"
}

@test "a hook with run: last that fails is named at the end of the setup screen" {
  create_last_hook 'exit 3'
  use_pretend_gum "a-last fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 1
  assert_contains "$output" "hooks/a-last.sh failed (exit 3)"
  assert_contains "$output" "failed: a-last"
}

@test "a gum that doesn't work is named, and the lists have numbers" {
  use_pretend_gum "broken"
  # 1 = fd, Enter = done, Enter = none required, Enter = bash, y = go on.
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  # What gum printed is cleared first.
  assert_contains "$output" $'\e[H\e[J'"[WARN] gum doesn't work here (exit code 2), so the lists have numbers"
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
  assert_exit_code 130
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

# Puts a file in the way of git and a folder in the way of fd.
make_configs_in_the_way() {
  echo "my own" >"$FAKE_HOME/.gitconfig"
  mkdir "$FAKE_HOME/.config/fd"
  echo "my own too" >"$FAKE_HOME/.config/fd/ignore"
}

@test "one yes covers the backups of the files and folders in the way" {
  make_configs_in_the_way
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "  move to .bak and replace:"
  assert_contains "$output" "    ~/.config/fd"$'\r\n'
  assert_contains "$output" "    ~/.gitconfig"$'\r\n'
  # "Go on?" is the only question.
  assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own too"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "--force asks too, names what it deletes, and never deletes a folder" {
  local files_before
  make_configs_in_the_way
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer n --force
  assert_exit_code 0
  assert_contains "$output" "Go on? [y/N]"
  assert_contains "$output" "  move to .bak and replace:"$'\r\n'"    ~/.config/fd"
  assert_contains "$output" "  delete without a backup:"$'\r\n'"    ~/.gitconfig"
  assert_nothing_changed "$files_before"

  printf '%s\n' "git fd" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y --force
  assert_exit_code 0
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own too"
}

@test "a folder stays when its .bak is there already, also with --force" {
  make_configs_in_the_way
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "older" >"$FAKE_HOME/.config/fd.bak/ignore"
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y --force
  assert_exit_code 1
  assert_contains "$output" "    ~/.config/fd (an old fd.bak is there too)"
  assert_contains "$output" "failed: fd"
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own too"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "older"
}

@test "after each gum list it says what was picked, and the titles fit in 40 columns" {
  # Enter on every list. With something ticked, gum leaves out the row under the
  # cursor, so the user has to see that nothing was added.
  use_pretend_gum "keep" "keep" "keep"
  run dotyard_with_answer n
  assert_contains "$output" "Nothing switched on (typing = filter)."
  assert_contains "$output" "Made required: nothing"
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--header Tab on/off, Enter done, Ctrl-C leaves"

  printf '%s\n' "fd" "fd" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer n
  assert_contains "$output" "Switched on: fd"
  assert_contains "$output" "Switched off: git"
  assert_contains "$output" "Made required: fd"

  # After only switching something off, there is no line about switching on.
  printf '%s\n' "(none" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer n
  assert_contains "$output" "Switched off: git"
  assert_not_contains "$output" "Nothing switched on"

  local title
  while IFS= read -r title; do
    if [[ ${#title} -gt 40 ]]; then
      fail_test "longer than 40 characters: $title"
    fi
  done < <(sed -n -e 's/ --placeholder.*//' -e 's/ --cursor.*//' -e 's/.*--header //p' -e '/^[A-Z]/p' "$FAKE_MACHINE/gum-log")
}

@test "a tool that was switched off stays off until it is picked again" {
  dotyard link fd
  install_starship_without_dotyard
  use_pretend_gum "git fd" "keep" "keep"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$output" "starship: unlinked (the package stays: dotyard didn't install it)"

  # Its program is still there. Setup, doctor and link leave it off.
  printf '%s\n' "keep" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_contains "$output" "Everything is already the way you want it"
  dotyard link git
  run --separate-stderr dotyard doctor
  assert_not_contains "$output$stderr" "starship: "
  assert_same_text "fd git" "$(tools_in_config tools)"

  # Picking it counts, also once it goes off the list by hand.
  printf '%s\n' "git fd starship" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_same_text "fd git starship" "$(tools_in_config tools)"
  assert_file_text "$FAKE_HOME/.local/state/dotyard/switched-off" ""
}

@test "a tool that dotyard unlink took off stays off" {
  dotyard link fd
  install_starship_without_dotyard
  dotyard link git
  assert_same_text "fd git starship" "$(tools_in_config tools)"
  dotyard unlink starship
  dotyard link git
  assert_same_text "fd git" "$(tools_in_config tools)"

  # The same for link without a tool, and for setup.
  dotyard link
  assert_same_text "fd git" "$(tools_in_config tools)"
  use_pretend_gum "keep" "keep" "keep"
  run dotyard_with_answer y
  assert_contains "$output" "Everything is already the way you want it"
  assert_same_text "fd git" "$(tools_in_config tools)"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"

  # Until the user links it again.
  dotyard link starship
  dotyard link
  assert_same_text "fd git starship" "$(tools_in_config tools)"
  assert_linked_to_repo "$FAKE_HOME/.config/starship.toml" starship/starship.toml
}

# Puts a pretend chsh on the fake machine. Argument 1: its exit code.
make_pretend_chsh() {
  printf '#!/bin/sh\necho "chsh $*" >>"%s"\nexit %s\n' "$COMMAND_LOG" "$1" >"$FAKE_MACHINE/commands/chsh"
  chmod 755 "$FAKE_MACHINE/commands/chsh"
}

@test "the login shell is saved after chsh worked, and not when it failed" {
  if ! grep -qx "$(command -v zsh)" /etc/shells; then
    skip "zsh isn't installed here"
  fi
  make_pretend_chsh 1
  use_pretend_gum "keep" "keep" "zsh"
  run dotyard_with_answer y
  assert_exit_code 1
  assert_contains "$output" "shell: the login shell wasn't changed; see the next steps at the end"
  assert_contains "$output" "not everything worked"
  assert_in_summary "login shell" "zsh (now bash)"
  assert_contains "$(cat "$COMMAND_LOG")" "chsh -s"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nshell = '

  # The question comes again, and without --force.
  make_pretend_chsh 0
  printf '%s\n' "keep" "keep" "zsh" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nshell = zsh'
}

@test "Enter keeps a login shell that dotyard can't set" {
  local config_before
  printf '#!/bin/sh\necho "me:x:1000:1000::/home/me:/bin/sh"\n' >"$FAKE_MACHINE/commands/getent"
  chmod 755 "$FAKE_MACHINE/commands/getent"
  make_pretend_chsh 0
  # 1 = fd, Enter = done, Enter = none required, Enter = sh, y = go on.
  run dotyard_with_answer $'1\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "Enter = sh, q = leave"
  assert_not_contains "$output" "login shell:"
  assert_not_contains "$(cat "$COMMAND_LOG")" "chsh"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nshell = '

  # dotyard.conf can't have sh, so another one in it stays.
  dotyard config set shell bash
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  run dotyard_with_answer $'\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "Everything is already the way you want it"
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before"
  assert_not_contains "$(cat "$COMMAND_LOG")" "chsh"
}

@test "a login shell that isn't installed is only listed when it is in the dotfiles repo" {
  local program_path
  # Everything on this machine except zsh and fish.
  mkdir "$FAKE_MACHINE/other-programs"
  for program_path in /bin/* /usr/bin/* /usr/local/bin/*; do
    case "${program_path##*/}" in
      zsh | fish) ;;
      *) ln -sf "$program_path" "$FAKE_MACHINE/other-programs/" ;;
    esac
  done
  FAKE_PATH="$FAKE_MACHINE/commands:$FAKE_MACHINE/installed-programs:$FAKE_MACHINE/other-programs"
  mkdir "$DOTFILES_REPO/config/fish"
  touch "$DOTFILES_REPO/config/fish/config.fish"
  # Enter for the tools and the required tools, then q at the list of login shells.
  run dotyard_with_answer $'\n\nq'
  assert_contains "$output" "Login shell"
  assert_contains "$output" ") bash"
  assert_contains "$output" ") fish"
  assert_not_contains "$output" "zsh"

  # The login shell of now is always there, and Enter keeps it.
  printf '#!/bin/sh\necho "me:x:1000:1000::/home/me:/somewhere/zsh"\n' >"$FAKE_MACHINE/commands/getent"
  chmod 755 "$FAKE_MACHINE/commands/getent"
  run dotyard_with_answer $'\n\nq'
  assert_contains "$output" ") zsh"
  assert_contains "$output" "Enter = zsh"
}

@test "Ctrl-C at a question says that nothing changed" {
  local files_before
  files_before="$(describe_home_and_repo)"
  # At the list of tools.
  run dotyard_with_ctrl_c "" "3) [ ] starship"
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
  # At "Go on?".
  run dotyard_with_ctrl_c $'1\n\n\n\n' "This will happen:"
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  assert_nothing_changed "$files_before"
}

@test "setup asks once whether to install gum" {
  skip_on_macos
  local question="Install gum for nicer lists? [Y/n]"
  # Not on a terminal that can't draw.
  run dotyard_with_answer q
  assert_not_contains "$output" "$question"
  EXTRA_ENVIRONMENT=(TERM=xterm)
  run dotyard_with_answer $'n\nq'
  assert_exit_code 0
  assert_contains "$output" "$question"
  assert_contains "$output" "1) [ ] fd"
  assert_not_contains "$(cat "$COMMAND_LOG")" "install -y gum"
  run dotyard_with_answer q
  assert_not_contains "$output" "$question"

  # Enter means yes. The package manager's gum isn't one that shows lists.
  rm "$FAKE_HOME/.local/state/dotyard/asked-to-install-gum"
  run dotyard_with_answer $'\nn'
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "install -y gum"
  assert_contains "$output" "Cancelled; only gum was installed."
}

@test "with more than ten tools, the summary has the number and the first ten" {
  local number
  for number in 1 2 3 4 5 6 7 8 9; do
    mkdir "$DOTFILES_REPO/config/tool$number"
    touch "$DOTFILES_REPO/config/tool$number/settings"
  done
  # a = all on.
  run dotyard_with_answer $'a\n\n\n\nn'
  assert_exit_code 0
  assert_contains "$output" "Looking at your tools..."
  assert_in_summary "install" "11: fd, starship, tool1, tool2, tool3, tool4, tool5, tool6, tool7, tool8 and 1 more"
}

@test "the summary lists new secrets with their files, and its yes counts for them" {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  echo "value: op://vault/item/field" >"$DOTFILES_REPO/config/git/ignore"
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer n
  assert_exit_code 0
  assert_contains "$output" "  get from your password manager:"
  assert_contains "$output" "    op://vault/item/field -> ~/.config/git/ignore"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
  assert_nothing_at "$FAKE_HOME/.local/state/dotyard/used-secrets"

  printf '%s\n' "git" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer y
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  assert_contains "$(cat "$FAKE_HOME/.config/git/ignore")" "pretend-secret"

  # A new secret in a file that is there already is in the summary too.
  echo "value: op://vault/item/other" >"$DOTFILES_REPO/config/git/ignore"
  printf '%s\n' "git" "keep" "keep" >"$FAKE_MACHINE/gum-answers"
  run dotyard_with_answer n
  assert_contains "$output" "    op://vault/item/other -> ~/.config/git/ignore"
  assert_not_contains "$output" "op://vault/item/field"
}

@test "the summary names a file that waits for the setting password_manager" {
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  mkdir "$FAKE_HOME/.config/git"
  echo "my own" >"$FAKE_HOME/.config/git/ignore"
  use_pretend_gum "git" "keep" "keep"
  run dotyard_with_answer n
  assert_exit_code 0
  assert_contains "$output" "  not filled in until you set password_manager in dotyard.conf:"
  assert_contains "$output" "    ~/.config/git/ignore"
  # It stays as it is, so it isn't in the part with backups.
  assert_not_contains "$output" "move to .bak"
}
