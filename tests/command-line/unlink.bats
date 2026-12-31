#!/usr/bin/env bats
#
# dotyard unlink: removes the package and the links, puts backups back, and
# keeps required tools.

load ../fake-machine

setup() {
  create_fake_machine
}

@test "unlink puts the backup back" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
  assert_nothing_at "$FAKE_HOME/.gitconfig.bak"
  # This one had no backup.
  assert_nothing_at "$FAKE_HOME/.config/git/ignore"
  assert_repo_unchanged
}

@test "unlink removes the package and takes the tool off dotyard.conf" {
  dotyard link fd starship
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_MACHINE/installed-programs/fdfind"
  # git is on the list because it is installed on this machine.
  assert_same_text "git starship" "$(tools_in_config tools)"
}

# Installs fd as the user would, without dotyard. The package has another name on
# Debian than with the pretend brew of macOS.
install_fd_without_dotyard() {
  "$FAKE_MACHINE/commands/apt" -o none install -y fd-find
  "$FAKE_MACHINE/commands/brew" install fd
}

@test "unlink leaves a package that dotyard didn't install" {
  install_fd_without_dotyard
  dotyard link fd
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_contains "$output" "fd: dotyard didn't install a package for it"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
  assert_file_text "$FAKE_MACHINE/installed-packages/fd" ""
}

@test "unlink leaves a package that the user removed and installed again" {
  dotyard link fd
  "$FAKE_MACHINE/commands/apt" -o none remove -y fd-find
  "$FAKE_MACHINE/commands/brew" uninstall fd
  # This run sees that it is gone.
  dotyard link git
  install_fd_without_dotyard
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
  assert_file_text "$FAKE_MACHINE/installed-packages/fd" ""
}

@test "unlink leaves a link to somewhere else alone" {
  ln -s /somewhere/else "$FAKE_HOME/.config/starship.toml"
  run --separate-stderr dotyard unlink starship
  assert_exit_code 0
  assert_contains "$stderr" "left it alone"
  assert_same_text "/somewhere/else" "$(readlink "$FAKE_HOME/.config/starship.toml")"
}

@test "link --required puts the tool under required" {
  run --separate-stderr dotyard link --required fd
  assert_exit_code 0
  assert_same_text "fd" "$(tools_in_config required)"
}

@test "unlink refuses a required tool" {
  dotyard link --required fd
  run --separate-stderr dotyard unlink fd
  assert_exit_code 1
  assert_contains "$stderr" "required"
  assert_linked_to_repo "$FAKE_HOME/.config/fd" fd
  assert_same_text "fd" "$(tools_in_config required)"
}

@test "unlink --force removes a required tool" {
  dotyard link --required fd
  run --separate-stderr dotyard unlink --force fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_same_text "" "$(tools_in_config required)"
}

@test "unlink without a tool and without a terminal says to name one" {
  run --separate-stderr dotyard unlink
  assert_exit_code 1
  assert_contains "$stderr" "the list of tools needs a terminal; name tools instead, e.g. dotyard unlink nvim"
}

@test "unlink without a tool asks once, and names the tools" {
  skip_without_terminal_support
  dotyard link fd starship
  local files_before
  files_before="$(describe_home_and_repo)"
  # The list is fd, git and starship.
  run dotyard_with_answer $'1 3\nn' unlink
  assert_exit_code 0
  assert_contains "$output" "Unlink and remove fd, starship? [y/N]"
  assert_same_text "$files_before" "$(describe_home_and_repo)"

  # git was there before dotyard.
  run dotyard_with_answer $'1 2\nn' unlink
  assert_contains "$output" "Unlink and remove fd. Unlink git (the package stays: dotyard didn't install it)? [y/N]"

  run dotyard_with_answer $'1 3\ny' unlink
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "\[y/N\]" <<<"$output")"
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_HOME/.config/starship.toml"
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "unlink from the list says when the package stays" {
  skip_without_terminal_support
  install_fd_without_dotyard
  dotyard link fd
  run dotyard_with_answer $'1\ny' unlink
  assert_exit_code 0
  assert_contains "$output" "fd: unlinked (the package stays: dotyard didn't install it)"
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
}

# Puts a pretend rm on the fake machine that can't remove one path.
# Argument 1: the full path.
make_rm_fail_for() {
  printf '#!/bin/sh\ncase "$*" in *"%s") exit 1 ;; esac\nexec /bin/rm "$@"\n' "$1" >"$FAKE_MACHINE/commands/rm"
  chmod 755 "$FAKE_MACHINE/commands/rm"
}

@test "unlink leaves the backup alone when it can't remove the link" {
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link fd
  make_rm_fail_for "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 1
  assert_contains "$stderr" "your backup is still at ~/.config/fd.bak"
  assert_file_text "$FAKE_HOME/.config/fd.bak/ignore" "my own"
  assert_same_text "fd git" "$(tools_in_config tools)"
  # Through the link, mv would put the backup in the repo.
  assert_repo_unchanged
}

@test "unlink says so when it can't remove a system file" {
  local system_file="$FAKE_MACHINE/system-file"
  dotyard link fd
  rm "$FAKE_HOME/.config/fd"
  cp "$DOTFILES_REPO/config/fd/ignore" "$system_file"
  printf '\n[[fd.link]]\nignore = %s\n' "$system_file" >>"$DOTYARD_CONFIG_FILE"
  make_rm_fail_for "$system_file"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 1
  assert_contains "$stderr" "couldn't remove $system_file"
  # The tool isn't finished, so its package stays too.
  assert_file_text "$FAKE_MACHINE/installed-packages/fd-find" ""
  assert_same_text "fd git" "$(tools_in_config tools)"
}

@test "unlink says so when it can't remove an old link to a whole folder" {
  dotyard link fd
  # The tool now has a link in the folder that is still a link itself.
  printf '\n[[fd.link]]\nignore = ~/.config/fd/other-name\n' >>"$DOTYARD_CONFIG_FILE"
  make_rm_fail_for "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 1
  assert_contains "$stderr" "couldn't remove the old folder link ~/.config/fd"
  assert_same_text "fd git" "$(tools_in_config tools)"
}

@test "link says so when it can't replace an old link to a whole folder" {
  dotyard link fd
  printf '\n[[fd.link]]\nignore = ~/.config/fd/ignore\n' >>"$DOTYARD_CONFIG_FILE"
  make_rm_fail_for "$FAKE_HOME/.config/fd"
  run --separate-stderr dotyard link fd
  assert_exit_code 1
  assert_contains "$stderr" "couldn't make ~/.config/fd a real folder"
  assert_repo_unchanged
}

@test "unlink never deletes a clone that has the dotfiles repo in it" {
  local clone_folder="$FAKE_HOME/plugins"
  git init --quiet --template= "$clone_folder"
  git -C "$clone_folder" remote add origin https://example.com/plugins.git
  mv "$DOTFILES_REPO" "$clone_folder/my-dotfiles"
  DOTFILES_REPO="$clone_folder/my-dotfiles"
  dotyard link fd
  printf '\n[[fd.clone]]\nhttps://example.com/plugins.git = ~/plugins\n' >>"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 1
  assert_contains "$stderr" "your dotfiles repo is in ~/plugins"
  assert_repo_unchanged
}

# Makes a repo of a plugin, and a clone of it that fd has in its [[clone]] section.
# Sets: PLUGIN_CLONE.
create_plugin_clone() {
  local plugin_repo="$FAKE_MACHINE/plugin-repo"
  PLUGIN_CLONE="$FAKE_HOME/plugins"
  git init --quiet --template= "$plugin_repo"
  echo "a plugin" >"$plugin_repo/plugin.zsh"
  printf '%s\n' "/custom/" "/cache/" >"$plugin_repo/.gitignore"
  git -C "$plugin_repo" add .
  commit_in_repo "$plugin_repo" "feat: a plugin"
  dotyard link fd
  printf '\n[[fd.clone]]\n%s = ~/plugins\n%s = ~/plugins/custom/inner\n' \
    "file://$plugin_repo" "file://$plugin_repo/.git" >>"$DOTYARD_CONFIG_FILE"
  dotyard link fd
}

@test "unlink removes a clone that nobody changed, and the clone inside it" {
  create_plugin_clone
  # The tool made this itself.
  mkdir "$PLUGIN_CLONE/cache"
  touch "$PLUGIN_CLONE/cache/list"
  run --separate-stderr dotyard unlink fd --dry-run
  assert_exit_code 0
  assert_not_contains "$stderr" "stays, because"
  assert_file_text "$PLUGIN_CLONE/plugin.zsh" "a plugin"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$PLUGIN_CLONE"
}

@test "unlink keeps a clone with work of the user in it" {
  create_plugin_clone
  # Checks that unlink keeps the clone. Argument 1: the reason it has to give.
  assert_clone_stays() {
    dotyard link fd
    run --separate-stderr dotyard unlink fd
    assert_exit_code 0
    assert_contains "$stderr" "~/plugins stays, because $1"
    # The rest of the tool goes.
    assert_nothing_at "$FAKE_HOME/.config/fd"
    assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
    assert_same_text "git" "$(tools_in_config tools)"
    assert_file_text "$PLUGIN_CLONE/.gitignore" $'/custom/\n/cache/'
  }

  echo "my change" >>"$PLUGIN_CLONE/plugin.zsh"
  assert_clone_stays "this was added or changed in it: plugin.zsh"
  # A commit that the server doesn't have, also when it is only in a stash.
  git -C "$PLUGIN_CLONE" -c user.name=Tester -c user.email=tester@example.com stash --quiet
  assert_clone_stays "it has a commit that isn't on the server"
  git -C "$PLUGIN_CLONE" stash drop --quiet

  echo "my file" >"$PLUGIN_CLONE/mine.zsh"
  assert_clone_stays "this was added or changed in it: mine.zsh"
  rm "$PLUGIN_CLONE/mine.zsh"
  # A file that the plugin's repo ignores is the user's too.
  mkdir -p "$PLUGIN_CLONE/custom"
  echo "my file" >"$PLUGIN_CLONE/custom/mine.zsh"
  assert_clone_stays "this was added or changed in it: custom/"
  rm -r "$PLUGIN_CLONE/custom"

  # git can't read this one.
  mv "$PLUGIN_CLONE/.git/index" "$FAKE_MACHINE/good-index"
  echo "broken" >"$PLUGIN_CLONE/.git/index"
  assert_clone_stays "git can't say what was changed in it"
  mv "$FAKE_MACHINE/good-index" "$PLUGIN_CLONE/.git/index"

  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$PLUGIN_CLONE"
}

# It can be a file that the user made, so dotyard only says how to put it back.
@test "unlink names a .bak whose link is gone already, and leaves it" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  rm "$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "If you want it back: mv $FAKE_HOME/.gitconfig.bak $FAKE_HOME/.gitconfig"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "unlink leaves a file that replaced the link, and names the backup" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  rm "$FAKE_HOME/.gitconfig"
  echo "newer" >"$FAKE_HOME/.gitconfig"
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "there is also a ~/.gitconfig.bak"
  assert_file_text "$FAKE_HOME/.gitconfig" "newer"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "unlink removes the link and package when the config is gone from the repo" {
  mkdir "$FAKE_HOME/.config/fd.bak"
  echo "my own" >"$FAKE_HOME/.config/fd.bak/ignore"
  dotyard link fd
  rm -r "$DOTFILES_REPO/config/fd"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.config/fd/ignore" "my own"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
}

@test "unlink takes a tool that only dotyard's record still knows" {
  dotyard link fd
  rm -r "$DOTFILES_REPO/config/fd"
  printf '%s\n' "[[tools]]" "git" >"$DOTYARD_CONFIG_FILE"
  run --separate-stderr dotyard unlink fd
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.config/fd"
  assert_nothing_at "$FAKE_MACHINE/installed-packages/fd-find"
}

# Prints the file where dotyard remembers which packages it installed.
print_package_record() {
  cat "$FAKE_HOME/.local/state/dotyard/package-managers"
}

@test "a package that another run remembered meanwhile stays in the record" {
  skip_on_macos
  # The other run is done while this one installs fd.
  mkdir -p "$FAKE_HOME/.local/state/dotyard"
  cat >"$FAKE_MACHINE/during-apt-update" <<'EOF'
echo "other-tool apt other-package" >>"$FAKE_MACHINE/home/.local/state/dotyard/package-managers"
EOF
  "$FAKE_MACHINE/commands/apt" -o none install -y other-package
  dotyard link fd
  assert_contains "$(print_package_record)" "other-tool apt other-package"
  assert_contains "$(print_package_record)" "fd apt fd-find"
}

@test "every link forgets the packages that are gone, without asking about each one" {
  skip_on_macos
  dotyard link fd starship
  # As when Ctrl-C comes just after a package was removed.
  rm "$FAKE_HOME/.local/state/dotyard/installed"
  "$FAKE_MACHINE/commands/apt" -o none remove -y fd-find
  : >"$COMMAND_LOG"
  dotyard link git
  assert_same_text "starship apt starship" "$(print_package_record)"
  # shellcheck disable=SC2016  # this is the text of the call, not a variable
  assert_not_contains "$(cat "$COMMAND_LOG")" 'dpkg-query -W -f=${Status} ${Version} starship'
}

@test "the record of packages stays whole when it can't be written" {
  skip_on_macos
  dotyard link fd
  printf '#!/bin/sh\ncase "$*" in *package-managers) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$FAKE_MACHINE/commands/mv"
  chmod 755 "$FAKE_MACHINE/commands/mv"
  run --separate-stderr dotyard link starship
  assert_contains "$stderr" "can't write ~/.local/state/dotyard/package-managers"
  assert_same_text "fd apt fd-find" "$(print_package_record)"
  assert_same_text "package-managers" "$(cd "$FAKE_HOME/.local/state/dotyard" && echo package-managers*)"
}

@test "link with a required tool that was removed without dotyard keeps it required" {
  dotyard link --required starship
  "$FAKE_MACHINE/commands/apt" -o none remove -y starship
  "$FAKE_MACHINE/commands/brew" uninstall starship
  run --separate-stderr dotyard link starship
  assert_exit_code 0
  assert_same_text "starship" "$(tools_in_config required)"
  assert_same_text "git" "$(tools_in_config tools)"
}

# With another suffix, a .bak can be the user's own.
@test "after a change of backup_suffix, unlink only names the .bak" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  dotyard config set backup_suffix .old
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_contains "$stderr" "If you want it back: mv $FAKE_HOME/.gitconfig.bak $FAKE_HOME/.gitconfig"
  assert_nothing_at "$FAKE_HOME/.gitconfig"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "my own"
}

@test "with a backup of both suffixes, unlink puts back the one of today and names the .bak" {
  echo "older" >"$FAKE_HOME/.gitconfig.bak"
  echo "newer" >"$FAKE_HOME/.gitconfig.old"
  dotyard link git
  dotyard config set backup_suffix .old
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig" "newer"
  assert_file_text "$FAKE_HOME/.gitconfig.bak" "older"
  assert_contains "$stderr" "there is also a ~/.gitconfig.bak; keep the one you want"
}
