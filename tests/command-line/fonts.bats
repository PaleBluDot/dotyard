#!/usr/bin/env bats
#
# The fonts in [[fonts]] of dotyard.conf: installing them from a package or from a pretend
# release of Nerd Fonts, and removing them. The fonts are small made-up files.

load ../fake-machine
load ../call-from-link

setup() {
  skip_on_macos
  create_fake_machine
  call_from_link install_fonts FAILED_FONTS
  FONTS_FOLDER="$FAKE_HOME/.local/share/fonts/dotyard"
  RELEASE_FOLDER="$FAKE_MACHINE/nerd-fonts"
  mkdir -p "$RELEASE_FOLDER"
  # A desktop.
  EXTRA_ENVIRONMENT=(WAYLAND_DISPLAY=wayland-0)
  create_font_commands
}

# ─── The pretend commands and fonts ─────────────────────────────────────

# Makes a pretend command. Argument 1: its name. Its code comes from stdin.
create_command() {
  rm -f "$FAKE_MACHINE/commands/$1"
  {
    printf '#!/bin/bash\nfake_machine="%s"\n' "$FAKE_MACHINE"
    cat
  } >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Makes the pretend curl, xz, fc-list and fc-cache.
create_font_commands() {
  # Serves the files in nerd-fonts/, only from the address of the newest release.
  create_command curl <<'EOF'
echo "curl $*" >>"$fake_machine/command-log"
release_url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download"
address="${*: -1}"
while [[ $# -gt 1 ]]; do
  if [[ $1 == -o ]]; then output_file="$2"; fi
  shift
done
[[ $address == "$release_url/"* ]] || exit 6
cp "$fake_machine/nerd-fonts/${address##*/}" "$output_file" 2>/dev/null || exit 22
EOF
  # The test image has no xz. tar only calls "xz -d", which gzip understands too.
  create_command xz <<<'exec gzip "$@"'
  # The font files of the user and of the pretend packages.
  create_command fc-list <<<'find "$HOME/.local/share/fonts" "$HOME/.fonts" -type f 2>/dev/null; true'
  create_command fc-cache <<<'echo "fc-cache $*" >>"$fake_machine/command-log"'
}

# Puts a font in the pretend release, from the folder new-font/, and empties that folder.
# Argument 1: the font. The rest: more options for tar.
release_font_files() {
  local font_name="$1"
  shift
  tar -czf "$RELEASE_FOLDER/$font_name.tar.xz" "$@" -C "$FAKE_MACHINE/new-font" .
  (cd "$RELEASE_FOLDER" && sha256sum -- *.tar.xz >SHA-256.txt)
  rm -rf "$FAKE_MACHINE/new-font"
}

# Puts a good font in the pretend release.
# Argument 1: the font. Argument 2: what the names of its files start with.
release_font() {
  mkdir -p "$FAKE_MACHINE/new-font"
  echo "a font" >"$FAKE_MACHINE/new-font/$2-Regular.ttf"
  echo "a license" >"$FAKE_MACHINE/new-font/LICENSE"
  echo "about it" >"$FAKE_MACHINE/new-font/README.md"
  release_font_files "$1"
}

# Writes a dotyard.conf with git as its only tool, and these fonts.
# Argument 1: the fonts. Empty for no [[fonts]] section.
write_config_with_fonts() {
  printf '%s\n' "[[tools]]" "git" >"$DOTYARD_CONFIG_FILE"
  if [[ -n $1 ]]; then
    printf '%s\n' "[[fonts]]" "nerd = $1" >>"$DOTYARD_CONFIG_FILE"
  fi
}

# Makes the fake machine an Arch one, with a pretend pacman that knows one font package.
pretend_to_be_arch() {
  local code_file
  printf 'ID=arch\nNAME=Pretended\n' >"$FAKE_MACHINE/os-release"
  code_file="$(grep -rl '^  local os_release_file="/etc/os-release"' "$(dirname "$DOTYARD_PROGRAM")" | head -n 1)"
  sed "s#^  local os_release_file=\"/etc/os-release\"#  local os_release_file=\"$FAKE_MACHINE/os-release\"#" \
    "$code_file" >"$FAKE_MACHINE/changed-code"
  cat "$FAKE_MACHINE/changed-code" >"$code_file"
  create_command pacman <<'EOF'
echo "pacman $*" >>"$fake_machine/command-log"
package="${*: -1}"
installed="$fake_machine/installed-packages/$package"
case "$1" in
  -Si) [[ $package == ttf-firacode-nerd ]] ;;
  -S) touch "$installed" ;;
  -R) rm "$installed" ;;
  -Qq) [[ -f $installed ]] && echo "$package" ;;
  -Q) [[ $# -gt 1 && -f $installed ]] && echo "$package 1.0" ;;
  *) exit 1 ;;
esac
EOF
}

# ─── Installing ─────────────────────────────────────────────────────────

@test "fonts: link downloads the missing fonts once" {
  release_font FiraCode FiraCodeNerdFont
  release_font JetBrainsMono JetBrainsMonoNerdFont
  write_config_with_fonts "FiraCode JetBrainsMono"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$output" "font FiraCode: installed"
  assert_file_text "$FONTS_FOLDER/FiraCode/FiraCodeNerdFont-Regular.ttf" "a font"
  assert_file_text "$FONTS_FOLDER/FiraCode/LICENSE" "a license"
  assert_file_text "$FONTS_FOLDER/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf" "a font"
  assert_nothing_at "$FONTS_FOLDER/FiraCode/README.md"
  assert_same_text "FiraCode JetBrainsMono" "$(ls -A "$FONTS_FOLDER" | paste -sd ' ' -)"
  assert_same_text "1" "$(grep -c '^fc-cache' "$COMMAND_LOG")"

  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" "curl"
  assert_not_contains "$(cat "$COMMAND_LOG")" "fc-cache"
}

@test "fonts: a font the user has is left alone, also by wipe" {
  skip_without_terminal_support
  mkdir -p "$FAKE_HOME/.fonts"
  echo "my own" >"$FAKE_HOME/.fonts/FiraCodeNerdFontMono-Bold.ttf"
  write_config_with_fonts FiraCode
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_not_contains "$(cat "$COMMAND_LOG")" "curl"
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.fonts/FiraCodeNerdFontMono-Bold.ttf" "my own"
}

@test "fonts: UbuntuMono doesn't count as Ubuntu" {
  mkdir -p "$FAKE_HOME/.fonts"
  touch "$FAKE_HOME/.fonts/UbuntuMonoNerdFont-Regular.ttf"
  release_font Ubuntu UbuntuNerdFont
  write_config_with_fonts "Ubuntu UbuntuMono"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text "Ubuntu" "$(ls -A "$FONTS_FOLDER")"
}

@test "fonts: without a desktop nothing happens, and one line says so" {
  release_font FiraCode FiraCodeNerdFont
  write_config_with_fonts FiraCode
  EXTRA_ENVIRONMENT=()
  create_command systemctl <<<'echo multi-user.target'
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text "1" "$(grep -c 'fonts: skipped, because this machine has no desktop' <<<"$output")"
  assert_not_contains "$(cat "$COMMAND_LOG")" "curl"
  assert_nothing_at "$FONTS_FOLDER"
}

@test "fonts: a dry run changes nothing" {
  release_font FiraCode FiraCodeNerdFont
  write_config_with_fonts FiraCode
  dotyard link git
  local files_before
  files_before="$(describe_home_and_repo)"
  : >"$COMMAND_LOG"
  run --separate-stderr dotyard link --dry-run
  assert_exit_code 0
  assert_contains "$output" "would download https://github.com/ryanoasis/nerd-fonts/releases/latest/download/FiraCode.tar.xz"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
  assert_not_contains "$(cat "$COMMAND_LOG")" "curl"
}

@test "fonts: xz is installed when it is missing" {
  release_font FiraCode FiraCodeNerdFont
  write_config_with_fonts FiraCode
  if [[ -x /usr/bin/xz ]]; then
    skip "this machine has xz itself"
  fi
  rm "$FAKE_MACHINE/commands/xz"
  dotyard link --dry-run
  run --separate-stderr dotyard link
  assert_contains "$(cat "$COMMAND_LOG")" "install -y xz-utils"
}

# ─── A download that isn't right ────────────────────────────────────────

# Checks that link installed nothing and said why, and that the other font is there.
# Argument 1: a part of the message.
assert_font_refused() {
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "$1"
  assert_same_text "JetBrainsMono" "$(ls -A "$FONTS_FOLDER")"
  assert_nothing_at "$FAKE_HOME/.local/share/fonts/outside.ttf"
}

@test "fonts: a font with a wrong checksum isn't installed, and the others are" {
  release_font FiraCode FiraCodeNerdFont
  release_font JetBrainsMono JetBrainsMonoNerdFont
  echo "something else" >>"$RELEASE_FOLDER/FiraCode.tar.xz"
  write_config_with_fonts "FiraCode JetBrainsMono"
  assert_font_refused "font FiraCode: FiraCode.tar.xz has the wrong SHA-256 checksum"
}

@test "fonts: a font without a checksum isn't installed" {
  release_font FiraCode FiraCodeNerdFont
  release_font JetBrainsMono JetBrainsMonoNerdFont
  grep -v FiraCode "$RELEASE_FOLDER/SHA-256.txt" >"$FAKE_MACHINE/other-checksums"
  cp "$FAKE_MACHINE/other-checksums" "$RELEASE_FOLDER/SHA-256.txt"
  write_config_with_fonts "FiraCode JetBrainsMono"
  assert_font_refused "expected one in SHA-256.txt"
}

@test "fonts: a font that can't be downloaded doesn't stop the others" {
  release_font JetBrainsMono JetBrainsMonoNerdFont
  write_config_with_fonts "FiraCode JetBrainsMono"
  assert_font_refused "FiraCode.tar.xz failed"
}

@test "fonts: an archive with links or with files for another folder isn't unpacked" {
  local kind
  release_font JetBrainsMono JetBrainsMonoNerdFont
  write_config_with_fonts "FiraCode JetBrainsMono"
  for kind in symlink hardlink outside absolute; do
    mkdir -p "$FAKE_MACHINE/new-font"
    echo "a font" >"$FAKE_MACHINE/new-font/FiraCodeNerdFont-Regular.ttf"
    case "$kind" in
      symlink)
        ln -s /etc/passwd "$FAKE_MACHINE/new-font/LICENSE"
        release_font_files FiraCode
        ;;
      hardlink)
        ln "$FAKE_MACHINE/new-font/FiraCodeNerdFont-Regular.ttf" "$FAKE_MACHINE/new-font/LICENSE"
        release_font_files FiraCode
        ;;
      outside) release_font_files FiraCode --transform 's#^.*Regular.ttf#../../outside.ttf#' ;;
      absolute) release_font_files FiraCode -P --transform "s#^.*Regular.ttf#$FAKE_HOME/outside.ttf#" ;;
    esac
    assert_font_refused "FiraCode.tar.xz has links in it, or files that belong in another folder"
    assert_nothing_at "$FAKE_HOME/outside.ttf"
  done
}

@test "fonts: something in the way of a font is left alone" {
  release_font FiraCode FiraCodeNerdFont
  mkdir -p "$FONTS_FOLDER"
  echo "my own" >"$FONTS_FOLDER/FiraCode"
  write_config_with_fonts FiraCode
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "FiraCode is in the way; left it alone"
  assert_file_text "$FONTS_FOLDER/FiraCode" "my own"
}

# ─── From a package ─────────────────────────────────────────────────────

@test "fonts: on Arch a font comes from pacman when it has it, and leaves with it" {
  pretend_to_be_arch
  release_font Hack HackNerdFont
  write_config_with_fonts "FiraCode Hack"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$(cat "$COMMAND_LOG")" "sudo pacman -S --needed --noconfirm ttf-firacode-nerd"
  assert_nothing_at "$FONTS_FOLDER/FiraCode"
  # pacman doesn't know this one.
  assert_file_text "$FONTS_FOLDER/Hack/HackNerdFont-Regular.ttf" "a font"

  write_config_with_fonts ""
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_nothing_at "$FAKE_MACHINE/installed-packages/ttf-firacode-nerd"
  assert_nothing_at "$FONTS_FOLDER"
}

@test "fonts: a font package that the user installed stays" {
  pretend_to_be_arch
  touch "$FAKE_MACHINE/installed-packages/ttf-firacode-nerd"
  write_config_with_fonts FiraCode
  dotyard link
  write_config_with_fonts ""
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/installed-packages/ttf-firacode-nerd" ""
}

# ─── Removing ───────────────────────────────────────────────────────────

@test "fonts: a font that is taken off the list is removed, and no other" {
  release_font FiraCode FiraCodeNerdFont
  release_font JetBrainsMono JetBrainsMonoNerdFont
  write_config_with_fonts "FiraCode JetBrainsMono"
  dotyard link
  mkdir "$FONTS_FOLDER/Hack"
  echo "my own" >"$FONTS_FOLDER/Hack/mine.ttf"
  write_config_with_fonts JetBrainsMono
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_contains "$output" "font FiraCode: removed"
  assert_same_text "Hack JetBrainsMono" "$(ls -A "$FONTS_FOLDER" | paste -sd ' ' -)"
}

@test "fonts: wipe names and removes the fonts that dotyard installed" {
  skip_without_terminal_support
  release_font FiraCode FiraCodeNerdFont
  write_config_with_fonts FiraCode
  dotyard link
  echo "my own" >"$FAKE_HOME/.local/share/fonts/mine.ttf"
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 0
  assert_contains "$output" "fonts that dotyard installed: FiraCode"
  assert_nothing_at "$FONTS_FOLDER"
  assert_file_text "$FAKE_HOME/.local/share/fonts/mine.ttf" "my own"
}

@test "fonts: a changed list of installed fonts can't remove another folder" {
  skip_without_terminal_support
  write_config_with_fonts ""
  dotyard link
  mkdir -p "$FONTS_FOLDER" "$FAKE_HOME/.local/share/keep"
  printf '%s\n' "font:../../keep release x" "font: release x" "font:.. release x" \
    >>"$FAKE_HOME/.local/state/dotyard/package-managers"
  run dotyard_with_answer "$(uname -n | cut -d. -f1)" wipe
  assert_exit_code 0
  if [[ ! -d $FAKE_HOME/.local/share/keep || ! -d $FONTS_FOLDER ]]; then
    fail_test "wipe removed a folder that isn't a font"
  fi
}

# ─── The list in dotyard.conf ───────────────────────────────────────────

@test "fonts: a wrong name is a mistake, with the closest names" {
  local wrong_name closest_names
  while IFS=: read -r wrong_name closest_names; do
    write_config_with_fonts "$wrong_name"
    run --separate-stderr dotyard doctor
    assert_exit_code 1
    assert_contains "$stderr" "Nerd Fonts has no font called ${wrong_name%% *}$closest_names (all names:"
  done <<'EOF'
firacode:; the closest: FiraCode
Fira Code:; the closest: FiraCode, FiraMono
JetBrains:; the closest: JetBrainsMono
Monaspice:; the closest: Monaspace
Plex:; the closest: IBMPlexMono
qqq:
$(id):
EOF
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "dotyard.conf has an error"
}

@test "fonts: nerd is the only key" {
  printf '%s\n' "[[fonts]]" "google = Roboto" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "unknown key google in [[fonts]] (use one of: nerd)"
}

@test "fonts: every font in dotyard's list has all four parts, once" {
  # shellcheck disable=SC2016  # the other Bash fills these in
  run "$TEST_BASH" -c 'source "$1"; printf "%s\n" "$NERD_FONTS" |
    awk "NF && NF != 4 { print } NF && seen[\$1]++ { print }"' fonts "$PROJECT_FOLDER/src/config/sections/fonts.sh"
  assert_exit_code 0
  assert_same_text "" "$output"
}
