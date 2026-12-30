#!/usr/bin/env bats
#
# The steps of the setup screen for the fonts, the password manager and the user's own
# repos. The other steps are in setup-screen.bats.
#
# The screens are: the tools, the required tools, the login shell, the fonts, and the first
# time the password manager. The fonts are small made-up files.

load ../fake-machine

setup() {
  skip_without_terminal_support
  create_fake_machine
  # A desktop, and a terminal that can draw.
  EXTRA_ENVIRONMENT=(TERM=xterm WAYLAND_DISPLAY=wayland-0)
  # Setup has asked about gum already.
  mkdir -p "$FAKE_HOME/.local/state/dotyard"
  touch "$FAKE_HOME/.local/state/dotyard/asked-to-install-gum"
  FONTS_FOLDER="$FAKE_HOME/.local/share/fonts/dotyard"
  create_font_commands
}

# Makes a pretend command. Argument 1: its name. Its code comes from stdin.
create_command() {
  rm -f "$FAKE_MACHINE/commands/$1"
  {
    printf '#!/bin/bash\nfake_machine="%s"\n' "$FAKE_MACHINE"
    cat
  } >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Makes a pretend release of Nerd Fonts with FiraCode and Hack, and the commands to
# download and unpack them.
create_font_commands() {
  local font_name
  mkdir "$FAKE_MACHINE/nerd-fonts" "$FAKE_MACHINE/new-font"
  for font_name in FiraCode Hack; do
    rm -f "$FAKE_MACHINE/new-font"/*
    echo "a font" >"$FAKE_MACHINE/new-font/${font_name}NerdFont-Regular.ttf"
    tar -czf "$FAKE_MACHINE/nerd-fonts/$font_name.tar.xz" -C "$FAKE_MACHINE/new-font" .
  done
  (cd "$FAKE_MACHINE/nerd-fonts" && sha256sum -- *.tar.xz >SHA-256.txt)
  create_command curl <<'EOF'
echo "curl $*" >>"$fake_machine/command-log"
address="${*: -1}"
while [[ $# -gt 1 ]]; do
  if [[ $1 == -o ]]; then output_file="$2"; fi
  shift
done
cp "$fake_machine/nerd-fonts/${address##*/}" "$output_file" 2>/dev/null || exit 22
EOF
  # The test image has no xz. tar only calls "xz -d", which gzip understands too.
  create_command xz <<<'exec gzip "$@"'
}

# Puts the pretend gum on the fake machine.
# Arguments: what the user does on each screen. See tests/fake-commands/gum.
use_pretend_gum() {
  ln -sf "$TESTS_FOLDER/fake-commands/gum" "$FAKE_MACHINE/commands/gum"
  printf '%s\n' "$@" >"$FAKE_MACHINE/gum-answers"
}

# Runs setup with gum.
# Argument 1: the answer to "Go on?". The rest: what the user does on each screen.
run_setup_with_gum() {
  local typed_answer="$1"
  shift
  use_pretend_gum "$@"
  run dotyard_with_answer "$typed_answer"
}

# Checks a line of the summary. Argument 1: what will be done. Argument 2: for what.
assert_in_summary() {
  assert_contains "$output" "$(printf '  %-24s %s' "$1:" "$2")"
}

# Makes a repo to clone. Sets: NOTES_ADDRESS.
create_repo_to_clone() {
  local repo_folder="$FAKE_MACHINE/github/me/notes"
  mkdir -p "$repo_folder"
  git init --quiet --template= "$repo_folder"
  echo "my notes" >"$repo_folder/README"
  git -C "$repo_folder" add README
  commit_in_repo "$repo_folder" "feat: first"
  NOTES_ADDRESS="file://$repo_folder"
}

# ─── Fonts ──────────────────────────────────────────────────────────────

@test "setup fonts: with gum, picked fonts are saved and installed, and a second run has nothing to do" {
  run_setup_with_gum y "git" "keep" "keep" "Hack FiraCode"
  assert_exit_code 0
  assert_contains "$output" "Fonts: FiraCode, Hack"$'\r'
  assert_in_summary "install fonts" "FiraCode, Hack"
  assert_contains "$output" "font FiraCode: installed"
  assert_contains "$output" "font FiraCode, font Hack"
  assert_file_text "$FONTS_FOLDER/FiraCode/FiraCodeNerdFont-Regular.ttf" "a font"
  assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = FiraCode Hack\n'

  : >"$FAKE_MACHINE/gum-log"
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "Everything is already the way you want it; nothing changed."
  assert_not_contains "$output" "Go on?"
  # The fonts of now are checked, and the password manager isn't asked again.
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--selected FiraCode,Hack -- (none of these) FiraCode JetBrainsMono"
  assert_not_contains "$(cat "$FAKE_MACHINE/gum-log")" "password manager"
}

@test "setup fonts: a font that is switched off is removed, and one of the user stays" {
  mkdir -p "$FAKE_HOME/.local/share/fonts/mine"
  echo "my own" >"$FAKE_HOME/.local/share/fonts/mine/MesloLGNerdFont-Regular.ttf"
  run_setup_with_gum y "git" "keep" "keep" "FiraCode Meslo"
  assert_exit_code 0
  assert_in_summary "add to your fonts" "Meslo (installed already)"

  run_setup_with_gum y "keep" "keep" "keep" "(none"
  assert_exit_code 0
  assert_in_summary "remove fonts" "FiraCode"
  assert_in_summary "take off your fonts" "Meslo (not removed)"
  assert_contains "$output" "font FiraCode: removed"
  assert_nothing_at "$FONTS_FOLDER/FiraCode"
  assert_file_text "$FAKE_HOME/.local/share/fonts/mine/MesloLGNerdFont-Regular.ttf" "my own"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = '
}

@test "setup fonts: without gum, a short list with the used ones, and m shows all" {
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" "[[fonts]]" "nerd = VictorMono" >"$DOTYARD_CONFIG_FILE"
  # Enter for the tools, the required ones and the shell. Then 1 = FiraCode on, 7 =
  # VictorMono off, m = all, Enter = done, n = don't go on.
  run dotyard_with_answer $'\n\n\n1 7\nm\n\nn'
  assert_exit_code 0
  assert_contains "$output" "   7) [x] VictorMono"
  assert_contains "$output" "   1) [x] FiraCode"
  assert_contains "$output" "   7) [ ] VictorMono"
  assert_contains "$output" ") [ ] ZedMono"
  # The short list comes twice, and the whole one once.
  assert_same_text 1 "$(grep -c "ZedMono" <<<"$output")"
  assert_in_summary "install fonts" "FiraCode"
  assert_in_summary "take off your fonts" "VictorMono (not removed)"
  assert_contains "$output" "Cancelled; nothing changed."
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "nerd = VictorMono"
  assert_nothing_at "$FONTS_FOLDER"
}

@test "setup fonts: a missing font from dotyard.conf counts when no tool changes" {
  dotyard link git
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" "[[fonts]]" "nerd = Hack Agave" >"$DOTYARD_CONFIG_FILE"
  # There is no Agave in the pretend release.
  run_setup_with_gum y "keep"
  assert_exit_code 1
  assert_in_summary "install fonts" "Hack, Agave"
  assert_contains "$output" "set up: font Hack"$'\r'
  assert_contains "$output" "failed: font Agave"
  assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"
}

@test "setup fonts: without a desktop there is no question, and the list stays" {
  EXTRA_ENVIRONMENT=(TERM=xterm)
  create_command systemctl <<<'echo multi-user.target'
  printf '%s\n' "[[tools]]" "git" "[[fonts]]" "nerd = Hack" >"$DOTYARD_CONFIG_FILE"
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_not_contains "$(cat "$FAKE_MACHINE/gum-log")" "Fonts"
  assert_not_contains "$output" "install fonts"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "nerd = Hack"
  assert_nothing_at "$FONTS_FOLDER"
}

@test "setup fonts: the sudo password for a font is asked before the work" {
  if [[ -x /usr/bin/xz ]]; then
    skip "this machine has xz itself"
  fi
  # xz-utils has to be installed first.
  rm "$FAKE_MACHINE/commands/xz"
  touch "$FAKE_MACHINE/sudo-is-forbidden"
  run_setup_with_gum y "git" "keep" "keep" "Hack"
  assert_exit_code 1
  assert_contains "$output" "switch these off: font Hack"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

# ─── The password manager ───────────────────────────────────────────────

@test "setup password manager: none is saved, and it isn't asked again" {
  run dotyard_with_answer $'\n\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "Number, Enter = none, q = leave:"
  assert_in_summary "password manager" "none"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = none\n'

  run dotyard_with_answer $'\n\n\n\ny'
  assert_exit_code 0
  assert_not_contains "$output" "password manager"
  assert_contains "$output" "Everything is already the way you want it"

  run --separate-stderr dotyard config set password_manager 1password
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = 1password\n'
}

@test "setup password manager: with 1password, the summary has the secrets and the files get them" {
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  mkdir -p "$FAKE_MACHINE/op-values/vault/item"
  printf 'pretend-secret' >"$FAKE_MACHINE/op-values/vault/item/field"
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  run_setup_with_gum y "git" "keep" "keep" "keep" "1password"
  assert_exit_code 0
  assert_in_summary "password manager" "1password"
  assert_contains "$output" "    secret://vault/item/field -> ~/.config/git/ignore"
  assert_not_contains "$output" "not filled in until"
  assert_not_contains "$output" "isn't installed"
  assert_contains "$(cat "$FAKE_HOME/.config/git/ignore")" "pretend-secret"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = 1password\n'
}

@test "setup password manager: without op it says what to do, and doesn't fail" {
  run_setup_with_gum y "git" "keep" "keep" "keep" "1password"
  assert_exit_code 0
  assert_in_summary "password manager" "1password (op isn't installed yet)"
  assert_contains "$output" "  - 1password: install op, its command line program"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = 1password\n'
}

# ─── The user's own repos ───────────────────────────────────────────────

@test "setup repos: a repo that isn't there is cloned, also when no tool changes" {
  create_repo_to_clone
  dotyard link git
  mkdir "$FAKE_HOME/mine"
  echo "my own" >"$FAKE_HOME/mine/file"
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" "[[repos]]" \
    "$NOTES_ADDRESS = ~/code/notes" "me/other = ~/mine" >"$DOTYARD_CONFIG_FILE"
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "  clone your repos:"$'\r\n'"    $NOTES_ADDRESS -> ~/code/notes"
  assert_contains "$output" "    ~/mine (something else than me/other)"
  assert_contains "$output" "set up: repo $NOTES_ADDRESS"
  assert_file_text "$FAKE_HOME/code/notes/README" "my notes"
  assert_same_text "file" "$(ls -A "$FAKE_HOME/mine")"

  # The folder in the way is no work.
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "Everything is already the way you want it"
}

@test "setup steps: a dry run and a no change nothing, also with --force" {
  local files_before
  create_repo_to_clone
  printf '%s\n' "[[tools]]" "git" "[[repos]]" "$NOTES_ADDRESS = ~/code/notes" >"$DOTYARD_CONFIG_FILE"
  dotyard link git --dry-run
  files_before="$(describe_home_and_repo)"
  use_pretend_gum "git" "keep" "keep" "Hack" "1password"
  run dotyard_with_answer "" --dry-run
  assert_exit_code 0
  assert_contains "$output" "Test: install font Hack"
  assert_contains "$output" "Test: clone $NOTES_ADDRESS"
  assert_same_text "$files_before" "$(describe_home_and_repo)"

  use_pretend_gum "git" "keep" "keep" "Hack" "1password"
  run dotyard_with_answer n --force
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "curl"
}

@test "setup steps: leaving at the fonts or the password manager changes nothing" {
  local files_before
  files_before="$(describe_home_and_repo)"
  run_setup_with_gum y "git" "keep" "keep" "leave"
  assert_exit_code 130
  run_setup_with_gum y "git" "keep" "keep" "Hack" "leave"
  assert_exit_code 130
  assert_contains "$output" "Cancelled; nothing changed."
  # Escape, which is q in a numbered list.
  run_setup_with_gum y "git" "keep" "keep" "Hack" "escape"
  assert_exit_code 0
  assert_contains "$output" "Cancelled; nothing changed."
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "setup steps: every title and row fits in a window of 40 columns" {
  local title
  run_setup_with_gum n "git"
  while IFS= read -r title; do
    if [[ ${#title} -gt 40 ]]; then
      fail_test "longer than 40 characters: $title"
    fi
  done < <(sed -n -e 's/ --placeholder.*//' -e 's/ --cursor.*//' -e '/^[A-Z]/p' "$FAKE_MACHINE/gum-log")
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "Which password manager do you have?"
}
