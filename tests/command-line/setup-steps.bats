#!/usr/bin/env bats
#
# The steps of the setup screen for the fonts, the password manager and the user's own
# repos. The other steps are in setup-screen.bats.
#
# The screens are: the tools, the required tools, the login shell, the fonts, and the
# password manager when a picked tool has a secret. The fonts are small made-up files.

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
  assert_contains "$output" "  - Choose a font in your terminal's settings, e.g. \"FiraCode Nerd Font\""
  assert_not_contains "$output" "also installs"
  assert_file_text "$FONTS_FOLDER/FiraCode/FiraCodeNerdFont-Regular.ttf" "a font"
  assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = FiraCode Hack\n'

  : >"$FAKE_MACHINE/gum-log"
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "Everything is already the way you want it; nothing changed."
  assert_not_contains "$output" "Go on?"
  # The fonts of now are checked.
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--selected FiraCode,Hack -- (none of these) FiraCode JetBrainsMono"
}

@test "setup fonts: a font that is switched off is removed, and one of the user stays" {
  mkdir -p "$FAKE_HOME/.local/share/fonts/mine"
  echo "my own" >"$FAKE_HOME/.local/share/fonts/mine/MesloLGNerdFont-Regular.ttf"
  run_setup_with_gum y "git" "keep" "keep" "FiraCode Meslo"
  assert_exit_code 0
  assert_in_summary "add to your fonts" "Meslo (installed already)"

  # A comment of the user in [[fonts]], next to the ones of a new dotyard.conf.
  sed -i 's/^nerd = .*/# my comment\n&/' "$DOTYARD_CONFIG_FILE"
  local config_without_fonts
  config_without_fonts="$(grep -v '^nerd = ' "$DOTYARD_CONFIG_FILE")"
  run_setup_with_gum y "keep" "keep" "keep" "(none"
  assert_exit_code 0
  assert_in_summary "remove fonts" "FiraCode"
  assert_in_summary "take off your fonts" "Meslo (not removed)"
  assert_contains "$output" "font FiraCode: removed"
  assert_nothing_at "$FONTS_FOLDER/FiraCode"
  assert_file_text "$FAKE_HOME/.local/share/fonts/mine/MesloLGNerdFont-Regular.ttf" "my own"
  # Only that line is gone.
  assert_contains "$config_without_fonts" $'\n[[fonts]]\n# my comment\n# Fonts with icons'
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_without_fonts"
  assert_contains "$output" "  unlinked: font FiraCode (removed)"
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
  # Each list comes once. After an answer there is only the line with the picked fonts.
  assert_same_text 2 "$(grep -c "\] VictorMono" <<<"$output")"
  assert_same_text 1 "$(grep -c "ZedMono" <<<"$output")"
  assert_in_summary "install fonts" "FiraCode"
  assert_in_summary "take off your fonts" "VictorMono (not removed)"
  assert_contains "$output" "Cancelled; nothing changed."
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "nerd = VictorMono"
  assert_nothing_at "$FONTS_FOLDER"
}

@test "setup fonts: without gum, a name is an answer too, and a wrong answer changes nothing" {
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" >"$DOTYARD_CONFIG_FILE"
  run dotyard_with_answer $'\n\n\niosevka, 4 fira\n99\nm\nm\nHack\n\nn'
  assert_exit_code 0
  assert_contains "$output" "Fonts with icons, for the terminal. Not sure? Press Enter."
  assert_contains "$output" "Fonts: Iosevka, Hack"
  assert_contains "$output" "\"99\" isn't a number between 1 and 6."
  # All fonts are there, so m is no choice any more.
  assert_contains "$output" "  no font or number: m"
  assert_contains "$output" "  no font or number: fira"
  assert_contains "$output" "Enter = continue, q = leave, or numbers or names to switch: "
  assert_same_text 1 "$(grep -c "ZedMono" <<<"$output")"
  assert_in_summary "install fonts" "Iosevka"
}

# Installs FiraCode and Hack with setup, and then takes them out of dotyard.conf.
# Argument 1: missing for no file, or without-fonts for a file without [[fonts]].
install_fonts_and_forget_them_in_config() {
  run_setup_with_gum y "git" "keep" "keep" "FiraCode Hack"
  assert_exit_code 0
  if [[ $1 == missing ]]; then
    rm "$DOTYARD_CONFIG_FILE"
  else
    printf '%s\n' "[[tools]]" "git" >"$DOTYARD_CONFIG_FILE"
  fi
}

@test "setup fonts: without [[fonts]] or dotyard.conf, the fonts of dotyard start switched on and stay" {
  local config_kind
  for config_kind in missing without-fonts; do
    install_fonts_and_forget_them_in_config "$config_kind"
    : >"$FAKE_MACHINE/gum-log"
    run_setup_with_gum y "git" "keep" "keep" "keep"
    assert_exit_code 0
    assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "--selected FiraCode,Hack --"
    assert_not_contains "$output" "remove fonts"
    assert_file_text "$FONTS_FOLDER/FiraCode/FiraCodeNerdFont-Regular.ttf" "a font"
    assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"
    # Without dotyard.conf there was nothing to do, so setup wrote nothing.
    if [[ $config_kind == without-fonts ]]; then
      assert_in_summary "add to your fonts" "FiraCode, Hack (installed already)"
      assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = FiraCode Hack'
    fi
  done
}

@test "setup fonts: without [[fonts]] or dotyard.conf, a font that is switched off is removed" {
  local config_kind
  for config_kind in missing without-fonts; do
    install_fonts_and_forget_them_in_config "$config_kind"
    run_setup_with_gum y "git" "keep" "keep" "Hack"
    assert_exit_code 0
    assert_in_summary "remove fonts" "FiraCode"
    assert_contains "$output" "font FiraCode: removed"
    assert_nothing_at "$FONTS_FOLDER/FiraCode"
    assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"
    assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = Hack'

    # All of them. FiraCode was installed last.
    install_fonts_and_forget_them_in_config "$config_kind"
    run_setup_with_gum y "git" "keep" "keep" "(none"
    assert_exit_code 0
    assert_in_summary "remove fonts" "Hack, FiraCode"
    assert_nothing_at "$FONTS_FOLDER"
    assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\nnerd = '
  done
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
  assert_in_summary "install fonts" "Hack"
  assert_contains "$output" "$(printf '\n%27s' "")(also installs xz-utils, to unpack them)"
  assert_contains "$output" "font Hack: packages or system files to change (xz-utils, to unpack fonts); sudo needs your password"
  assert_contains "$output" "switch these off: font Hack"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

# ─── The password manager ───────────────────────────────────────────────

# Checks that the last setup didn't ask about the password manager, didn't name it and
# saved nothing about it.
assert_no_password_question() {
  assert_exit_code 0
  assert_not_contains "$output$(cat "$FAKE_MACHINE/gum-log")" "password manager"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = '
}

@test "setup password manager: only asked once a picked tool has a secret" {
  # No secrets at all.
  run_setup_with_gum y "git"
  assert_no_password_question
  # The second run has nothing to do.
  run_setup_with_gum y "keep"
  assert_no_password_question
  assert_contains "$output" "Everything is already the way you want it; nothing changed."

  # A secret in a tool that isn't picked.
  echo "a={{ op://vault/item/field }}" >"$DOTFILES_REPO/config/starship/starship.toml"
  run_setup_with_gum y "keep"
  assert_no_password_question
  assert_contains "$output" "Everything is already the way you want it; nothing changed."

  # Now that tool is picked.
  run_setup_with_gum y "git starship" "keep" "keep" "keep" "1password"
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "Which password manager do you have?"
  assert_in_summary "password manager" "1password (op isn't installed yet)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = 1password\n'
}

@test "setup password manager: none is saved, and it isn't asked again" {
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  run dotyard_with_answer $'\n\n\n\n\ny'
  assert_exit_code 0
  assert_contains "$output" "Number, Enter = none, q = leave:"
  assert_in_summary "password manager" "none"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = none\n'

  run dotyard_with_answer $'\n\n\n\nn'
  assert_exit_code 0
  assert_not_contains "$output" "Which password manager"
  assert_not_contains "$output" "  password manager:"
  assert_contains "$output" "Cancelled; nothing changed."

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
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  run_setup_with_gum y "git" "keep" "keep" "keep" "1password"
  assert_exit_code 0
  assert_in_summary "password manager" "1password (op isn't installed yet)"
  assert_contains "$output" "  - 1password: install op, its command line program"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" $'\npassword_manager = 1password\n'
}

@test "setup password manager: without op, a file with a secret waits and the rest is set up" {
  local setup_run
  # The first and the second run say the same.
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  mkdir "$FAKE_HOME/.config/git"
  echo "my own" >"$FAKE_HOME/.config/git/ignore"
  # The second time, the question about the password manager doesn't come.
  for setup_run in 1 2; do
    run_setup_with_gum y "git" "keep" "keep" "keep" "1password"
    assert_exit_code 0
    assert_contains "$output" "  not filled in until op is installed:"$'\r\n'"    ~/.config/git/ignore"
    assert_not_contains "$output" "get from your password manager"
    assert_not_contains "$output" "move to .bak"
    # The page to install it from comes between these two.
    assert_contains "$output" "  - 1password: install op, its command line program"
    assert_contains "$output" ", and add your account to it"$'\r\n'"  - git: fill in ~/.config/git/ignore with: dotyard link git"
    assert_not_contains "$output" "failed"
    assert_contains "$output" "git: installed, but not all its files are filled in yet"
    assert_contains "$output" "  waiting for a secret: git"
    assert_not_contains "$output" "installed and linked"
    assert_not_contains "$output" "set up:"
    assert_not_contains "$output" "already right"
    assert_linked_to_repo "$FAKE_HOME/.gitconfig" "git/gitconfig"
    assert_file_text "$FAKE_HOME/.config/git/ignore" "my own"
    assert_same_text "git" "$(tools_in_config tools)"
  done
}

@test "setup password manager: with none, a file with a secret waits too, and the next steps fill it in" {
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  run_setup_with_gum y "git" "keep" "keep" "keep" "none"
  assert_exit_code 0
  assert_contains "$output" "  - Choose a password manager: dotyard config set password_manager 1password"$'\r\n'"  - 1password: install op, its command line program"
  assert_contains "$output" ", and add your account to it"$'\r\n'"  - git: fill in ~/.config/git/ignore with: dotyard link git"
  assert_not_contains "$output" "failed"
  assert_nothing_at "$FAKE_HOME/.config/git/ignore"

  # The three steps, in that order.
  run dotyard config set password_manager 1password
  assert_exit_code 0
  ln -s "$TESTS_FOLDER/fake-commands/op" "$FAKE_MACHINE/commands/op"
  mkdir -p "$FAKE_MACHINE/op-values/vault/item"
  printf 'pretend-secret' >"$FAKE_MACHINE/op-values/vault/item/field"
  run dotyard_with_answer y link git
  assert_exit_code 0
  assert_contains "$(cat "$FAKE_HOME/.config/git/ignore")" "pretend-secret"
}

@test "setup password manager: when this run installs op, the account has to be added first" {
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  # fd comes before git, and its hook puts the pretend op in place.
  mkdir "$FAKE_HOME/.config/dotyard/hooks"
  echo "ln -s '$TESTS_FOLDER/fake-commands/op' '$FAKE_MACHINE/commands/op'" >"$FAKE_HOME/.config/dotyard/hooks/fd.sh"
  chmod -R go-w "$FAKE_HOME/.config"
  run_setup_with_gum y "fd git" "keep" "keep" "keep" "1password"
  assert_exit_code 0
  assert_contains "$output" "  - 1password: add your account to op, its command line program"$'\r\n'"  - git: fill in ~/.config/git/ignore with: dotyard link git"
  assert_not_contains "$output" "install op"
  assert_nothing_at "$FAKE_HOME/.config/git/ignore"
  assert_nothing_at "$FAKE_MACHINE/op-calls"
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

  # The folder in the way is no work, but it is named.
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "  in the way, so not cloned:"$'\r\n'"    ~/mine (something else than me/other)"
  assert_contains "$output" "The rest is already the way you want it; nothing changed."
  assert_not_contains "$output" "Everything is already"
  assert_not_contains "$output" "Go on?"
}

@test "setup repos: a clone that fails halfway isn't called cloned" {
  create_repo_to_clone
  # git can download this repo, but writing its files fails.
  echo "* filter=broken" >"$FAKE_MACHINE/github/me/notes/.gitattributes"
  git -C "$FAKE_MACHINE/github/me/notes" add .gitattributes
  commit_in_repo "$FAKE_MACHINE/github/me/notes" "test: use a filter"
  printf '[filter "broken"]\n  smudge = false\n  required = true\n' >>"$DOTFILES_REPO/config/git/gitconfig"
  dotyard link git
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" "[[repos]]" \
    "$NOTES_ADDRESS = ~/notes" >"$DOTYARD_CONFIG_FILE"
  run_setup_with_gum y "keep"
  assert_exit_code 1
  assert_contains "$output" "failed: repo $NOTES_ADDRESS"
  assert_not_contains "$output" "cloned into"
  assert_not_contains "$output" "set up:"
}

@test "setup repos: a clone that isn't complete is named, also when there is nothing to do" {
  create_repo_to_clone
  dotyard link git
  git clone --quiet "$NOTES_ADDRESS" "$FAKE_HOME/notes"
  # git writes the index last.
  rm "$FAKE_HOME/notes/.git/index"
  printf '%s\n' "[[settings]]" "password_manager = none" "[[tools]]" "git" "[[repos]]" \
    "$NOTES_ADDRESS = ~/notes" >"$DOTYARD_CONFIG_FILE"
  run_setup_with_gum y "keep"
  assert_exit_code 0
  assert_contains "$output" "  not complete, see dotyard doctor:"$'\r\n'"    ~/notes ($NOTES_ADDRESS)"
  assert_contains "$output" "The rest is already the way you want it; nothing changed."
  assert_not_contains "$output" "Go on?"
}

@test "setup steps: a dry run and a no change nothing, also with --force" {
  local files_before
  create_repo_to_clone
  printf '%s\n' "[[tools]]" "git" "[[repos]]" "$NOTES_ADDRESS = ~/code/notes" >"$DOTYARD_CONFIG_FILE"
  dotyard link git --dry-run
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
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
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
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
  echo "{{ secret://vault/item/field }}" >"$DOTFILES_REPO/config/git/ignore"
  run_setup_with_gum n "git"
  while IFS= read -r title; do
    if [[ ${#title} -gt 40 ]]; then
      fail_test "longer than 40 characters: $title"
    fi
  done < <(sed -n -e 's/ --placeholder.*//' -e 's/ --cursor.*//' -e '/^[A-Z]/p' "$FAKE_MACHINE/gum-log")
  assert_contains "$(cat "$FAKE_MACHINE/gum-log")" "Which password manager do you have?"
  assert_contains "$output" "To fill in the secrets in your configs:"
}
