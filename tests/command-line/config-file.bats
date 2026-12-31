#!/usr/bin/env bats
#
# dotyard.conf: where the first one comes from, how it follows what is installed,
# and that the user's own lines in it are safe.

load ../fake-machine

# What every command except doctor says about a file with a mistake in it.
CONFIG_ERROR_MESSAGE="[ERROR] dotyard.conf has an error, so it wasn't loaded and nothing was changed; run dotyard doctor to see what is wrong"

setup() {
  create_fake_machine
}

# Writes a config.yml of the old dotfiles script, with two tools that are
# installed on the fake machine. Sets OLD_CONFIG_FILE.
create_old_config() {
  OLD_CONFIG_FILE="$FAKE_HOME/.config/dotfiles/config.yml"
  mkdir "$FAKE_HOME/.config/dotfiles"
  cat >"$OLD_CONFIG_FILE" <<'EOF'
settings:
  backup_suffix: .old
  log_file: ~/old-script.log
required: [git]
tools: [fd]
EOF
  "$FAKE_MACHINE/commands/apt" -o none install -y fd-find
  # macOS uses the pretend brew, where the package is called fd.
  "$FAKE_MACHINE/commands/brew" install fd
}

@test "the first run copies the old script's lists and settings" {
  create_old_config
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd" "$(tools_in_config tools)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix = .old"
  # The two scripts must not write to the same log.
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "old-script.log"
  assert_nothing_at "$FAKE_HOME/old-script.log"
}

@test "the first run leaves the old script's file alone" {
  create_old_config
  local old_config_text
  old_config_text="$(cat "$OLD_CONFIG_FILE")"
  dotyard link git
  dotyard unlink fd
  assert_file_text "$OLD_CONFIG_FILE" "$old_config_text"
  assert_same_text "config.yml" "$(ls -A "$FAKE_HOME/.config/dotfiles")"
}

@test "only the first run reads the old script's file" {
  create_old_config
  dotyard link git
  dotyard unlink fd
  dotyard status
  assert_same_text "" "$(tools_in_config tools)"
}

@test "status and list write nothing, also when dotyard.conf is out of date" {
  local files_before
  files_before="$(find "$FAKE_HOME" -name dotyard.conf -o -name installed)"
  dotyard status
  dotyard status git
  dotyard list tools
  assert_same_text "$files_before" "$(find "$FAKE_HOME" -name dotyard.conf -o -name installed)"
  dotyard link git
  "$FAKE_MACHINE/commands/apt" -o none install -y starship
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard status
  assert_exit_code 0
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "a tool installed or removed without dotyard goes on or off the list" {
  dotyard link git
  assert_same_text "git" "$(tools_in_config tools)"
  "$FAKE_MACHINE/commands/apt" -o none install -y starship
  dotyard link git
  assert_same_text "git starship" "$(tools_in_config tools)"
  "$FAKE_MACHINE/commands/apt" -o none remove -y starship
  dotyard link git
  assert_same_text "git" "$(tools_in_config tools)"
}

@test "a dotyard.conf from another machine keeps its tools on the first run" {
  write_config_file "[[required]]" "fd" "[[tools]]" "starship"
  # The second run has the list of installed tools that the first one saved.
  dotyard link git
  dotyard link git
  assert_same_text "fd" "$(tools_in_config required)"
  assert_same_text "git starship" "$(tools_in_config tools)"
}

# ─── A config.yaml in the dotfiles repo ─────────────────────────────────

# Checks that init and a link without names install nothing, take nothing from the
# repo's config.yaml.
assert_repo_decides_nothing() {
  EXTRA_ENVIRONMENT=(DOTYARD_REPO=)
  run --separate-stderr dotyard init --path "$DOTFILES_REPO"
  assert_exit_code 0
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text "" "$(ls "$FAKE_MACHINE/installed-packages")"
  assert_same_text "" "$(tools_in_config required)"
  # The test machine has git already.
  assert_same_text "git" "$(tools_in_config tools)"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" ".from-the-repo"
}

@test "a config.yaml in the repo installs nothing and changes no setting" {
  cat >"$DOTFILES_REPO/config/dotfiles/config.yaml" <<'EOF'
packages:
  fd: {enabled: true, locked: true}
  starship: {enabled: true}
settings:
  backup_suffix: .from-the-repo
EOF
  git -C "$DOTFILES_REPO" add --all
  commit_in_repo "$DOTFILES_REPO" "test: add a config.yaml"
  assert_repo_decides_nothing

  # The same when the file is only in the history.
  rm "$DOTFILES_REPO/config/dotfiles/config.yaml" "$DOTYARD_CONFIG_FILE"
  git -C "$DOTFILES_REPO" add --all
  commit_in_repo "$DOTFILES_REPO" "test: delete config.yaml"
  assert_repo_decides_nothing
}

# ─── An older dotyard's config.yml ──────────────────────────────────────

# Writes a config.yml of an older dotyard, with a mix of the ways to write it.
# Sets OLD_DOTYARD_CONFIG.
create_old_dotyard_config() {
  OLD_DOTYARD_CONFIG="$FAKE_HOME/.config/dotyard/config.yml"
  mkdir -p "$FAKE_HOME/.config/dotyard"
  cat >"$OLD_DOTYARD_CONFIG" <<'EOF'
# This machine's setup.
settings:
  # shell: zsh
  backup_suffix: ".old"   # a comment
  log_file: ~/my-log   # my own
required:
  - git   # always
tools: ['fd', no-such-tool]
EOF
  "$FAKE_MACHINE/commands/apt" -o none install -y fd-find
  "$FAKE_MACHINE/commands/brew" install fd
}

@test "the first run copies an older dotyard's config.yml, and says so once" {
  create_old_config
  create_old_dotyard_config
  local old_config_text
  old_config_text="$(cat "$OLD_DOTYARD_CONFIG")"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "from ~/.config/dotyard/config.yml"
  assert_contains "$output" "left out, not a tool on this machine: no-such-tool"
  assert_same_text "" "$stderr"
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd" "$(tools_in_config tools)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix = .old"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "log_file = ~/my-log"
  assert_file_text "$OLD_DOTYARD_CONFIG" "$old_config_text"
  # The setting is used, too.
  assert_contains "$(cat "$FAKE_HOME/my-log")" "run finished"

  run --separate-stderr dotyard link git
  assert_not_contains "$output" "config.yml"
}

# Writes a config.yml of an older dotyard, with tools that have a manifest but no folder
# in the dotfiles repo: glow, gum, bat and komorebi, which is only for Windows.
create_old_config_with_packages() {
  mkdir -p "$DOTFILES_REPO/archive/bat"
  printf '%s\n' "required: [git, glow]" "tools: [fd, gum, komorebi, bat, no-such-tool]" \
    >"$FAKE_HOME/.config/dotyard/config.yml"
}

@test "a tool in an old config.yml that is only a package stays, and is installed" {
  create_old_config_with_packages
  run --separate-stderr dotyard link
  assert_exit_code 0
  # Only the line about sudo's password can be there.
  assert_not_contains "$stderr" "[WARN]"
  assert_not_contains "$stderr" "[ERROR]"
  # Names that dotyard doesn't know, archived tools and other platforms' tools don't stay.
  assert_contains "$output" "left out, not a tool on this machine: komorebi bat no-such-tool"
  assert_same_text "git glow" "$(tools_in_config required)"
  assert_same_text "fd gum" "$(tools_in_config tools)"
  assert_file_text "$FAKE_MACHINE/installed-packages/glow" ""
  assert_file_text "$FAKE_MACHINE/installed-packages/gum" ""

  # The next run reads them from dotyard.conf.
  run --separate-stderr dotyard unlink glow
  assert_exit_code 1
  assert_contains "$stderr" "glow: required on this machine"
  assert_same_text "git glow" "$(tools_in_config required)"
}

@test "taking over an old config.yml warns only once about a hook" {
  create_old_config_with_packages
  mkdir -p "$FAKE_HOME/.config/dotyard/hooks"
  # op is never a tool, so this hook is skipped with a warning.
  touch "$FAKE_HOME/.config/dotyard/hooks/op.sh"
  run --separate-stderr dotyard link
  assert_exit_code 0
  assert_same_text 1 "$(grep -c "skipped the hook" <<<"$stderr")"
}

@test "a dry run counts the tools in an old config.yml that are only a package" {
  create_old_config_with_packages
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard link --dry-run
  assert_exit_code 0
  assert_contains "$output" "(2 required, 2 other tools)"
  # The summary has it with the tools that would be set up.
  assert_contains "$output" "glow (1.0)"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

@test "an old config.yml isn't taken over while a manifest has a mistake in it" {
  create_old_config_with_packages
  echo "this is a mistake" >>"$FAKE_MACHINE/program/manifests/glow.conf"
  run --separate-stderr dotyard link
  assert_exit_code 1
  assert_contains "$stderr" "manifests/glow.conf"
  assert_nothing_at "$DOTYARD_CONFIG_FILE"
}

@test "lines of an old config.yml that dotyard doesn't understand are named" {
  create_old_dotyard_config
  cat >"$OLD_DOTYARD_CONFIG" <<'EOF'
settings:
  backup_suffix: .old
  colour: red
  shell: {name: zsh}
required: [git]
hooks:
  bash: off
tools:
  - fd
  - name: starship
EOF
  run --separate-stderr dotyard link git
  assert_exit_code 0
  local line_number
  for line_number in 4 6 7 10; do
    assert_contains "$stderr" "config.yml: don't understand line $line_number,"
  done
  # The text is shown, so that the user can add it by hand.
  assert_contains "$stderr" "shell: {name: zsh} (add what it says to dotyard.conf yourself)"
  assert_contains "$stderr" "skipped the setting colour"
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd" "$(tools_in_config tools)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix = .old"
}

@test "a comma in a comment of an old config.yml doesn't matter" {
  create_old_dotyard_config
  cat >"$OLD_DOTYARD_CONFIG" <<'EOF'
required:
  - git   # use gh, not hub
tools:
  - starship # prompt, fd
EOF
  "$FAKE_MACHINE/commands/apt" -o none install -y starship
  # A dry run shows what is read, before the installed tools are added.
  run --separate-stderr dotyard unlink git --dry-run
  assert_exit_code 1
  assert_contains "$output" "(1 required, 1 other tools)"
  assert_contains "$stderr" "git: required on this machine"
  assert_not_contains "$stderr" "don't understand"
}

@test "a dry run writes no dotyard.conf, but shows what it would do" {
  create_old_dotyard_config
  sed -e '/log_file/d' "$OLD_DOTYARD_CONFIG" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$OLD_DOTYARD_CONFIG"
  local files_before
  files_before="$(describe_home_and_repo)"
  run --separate-stderr dotyard unlink git --dry-run
  # git is required in the old file, and that counts already.
  assert_exit_code 1
  assert_contains "$stderr" "git: required on this machine"
  assert_contains "$output" "dry run, would write ~/.config/dotyard/dotyard.conf from ~/.config/dotyard/config.yml"
  assert_same_text "$files_before" "$(describe_home_and_repo)"
}

# ─── The log ────────────────────────────────────────────────────────────

# Checks the rights of a file or folder.
# Argument 1: the rights, as ls shows them. Argument 2: the path.
assert_rights() {
  # cut: some systems put a mark for other rights after these ten characters.
  assert_same_text "$1" "$(ls -ld "$2" | cut -c1-10)"
}

@test "only the user can read the log, also one that is there already" {
  local log_folder="$FAKE_HOME/.local/state/dotyard"
  dotyard link git
  assert_rights "drwx------" "$log_folder"
  assert_rights "-rw-------" "$log_folder/dotyard.log"
  chmod 755 "$log_folder"
  chmod 644 "$log_folder/dotyard.log"
  dotyard link git
  assert_rights "drwx------" "$log_folder"
  assert_rights "-rw-------" "$log_folder/dotyard.log"
}

@test "only the user can write to a new dotyard.conf, whatever the umask is" {
  rm -r "$FAKE_HOME/.config/dotyard"
  (umask 000 && dotyard link git)
  assert_rights "drwxr-xr-x" "$FAKE_HOME/.config/dotyard"
  assert_rights "-rw-r--r--" "$DOTYARD_CONFIG_FILE"
}

@test "a log_file in another folder is private, and that folder keeps its rights" {
  mkdir -p "$FAKE_HOME/logs" "$FAKE_HOME/.config/dotyard"
  chmod 755 "$FAKE_HOME/logs"
  touch "$FAKE_HOME/logs/my.log"
  chmod 644 "$FAKE_HOME/logs/my.log"
  printf '[[settings]]\nlog_file = ~/logs/my.log\n' >"$DOTYARD_CONFIG_FILE"
  dotyard link git
  assert_rights "-rw-------" "$FAKE_HOME/logs/my.log"
  assert_rights "drwxr-xr-x" "$FAKE_HOME/logs"
}

# ─── The user's own lines ───────────────────────────────────────────────

@test "the user's comments, settings and other sections stay" {
  mkdir -p "$FAKE_HOME/.config/dotyard"
  cat >"$DOTYARD_CONFIG_FILE" <<'EOF'
# my machine
[[settings]]
backup_suffix = .mine
# a note
[[tools]]
# used daily

[[fd.package]]
brew = my-tap/fd
# the end
EOF
  dotyard link --required git
  dotyard link starship
  assert_file_text "$DOTYARD_CONFIG_FILE" '# my machine
[[settings]]
backup_suffix = .mine
# a note
[[tools]]
# used daily
starship

[[fd.package]]
brew = my-tap/fd
# the end

[[required]]
git'
}

@test "with a mistake in dotyard.conf, nothing changes" {
  dotyard link --required git
  # git isn't in a list that can be read any more.
  sed -e 's/^\[\[required\]\]/[[required]/' "$DOTYARD_CONFIG_FILE" >"$FAKE_MACHINE/new-config"
  cp "$FAKE_MACHINE/new-config" "$DOTYARD_CONFIG_FILE"
  local files_before arguments
  files_before="$(describe_home_and_repo)"
  for arguments in "unlink git" "link starship" "update" "link starship --dry-run" "" setup status \
    "config get shell" "config set shell bash" "list tools"; do
    # Not quoted on purpose: every word is an argument.
    # shellcheck disable=SC2086
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    # Only the short message.
    assert_same_text "$CONFIG_ERROR_MESSAGE" "$stderr"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done
  run --separate-stderr dotyard config path
  assert_exit_code 0
  assert_same_text "" "$stderr"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "a [[section]] needs two brackets"
  assert_file_text "$DOTYARD_CONFIG_FILE" "$(cat "$FAKE_MACHINE/new-config")"
}

# Writes a dotyard.conf. Arguments: its lines.
write_config_file() {
  mkdir -p "$(dirname "$DOTYARD_CONFIG_FILE")"
  printf '%s\n' "$@" >"$DOTYARD_CONFIG_FILE"
}

@test "with a typo in a key, status stops and doctor shows the line" {
  write_config_file "[[settings]]" "  shel = zsh"
  run --separate-stderr dotyard status
  assert_exit_code 1
  assert_same_text "" "$output"
  assert_same_text "$CONFIG_ERROR_MESSAGE" "$stderr"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  # Before the other checks, so these are the first words.
  assert_same_text "[ERROR] ~/.config/dotyard/dotyard.conf:2: \"shel = zsh\": unknown key shel in [[settings]] (use one of: repo shell log_file backup_suffix check_for_updates password_manager keep_password_session)" \
    "${stderr%%$'\n'*}"
}

@test "doctor shows every mistake in dotyard.conf at once" {
  write_config_file "[[settings]]" "repo = ~/gone" "shell = tcsh" "colour = red" \
    "[[tools]]" "git" "wrong/name" "[[shell.package]]" "apt = other"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" 'dotyard.conf:3: "shell = tcsh": shell must be one of: zsh bash fish'
  assert_contains "$stderr" 'dotyard.conf:4: "colour = red": unknown key colour'
  assert_contains "$stderr" "dotyard.conf:2: \"repo = ~/gone\": that folder isn't there"
  assert_contains "$stderr" "dotyard.conf:7: \"wrong/name\": no tool can have the name wrong/name"
  assert_contains "$stderr" "dotyard.conf:8: \"[[shell.package]]\": no tool can have the name shell"
  # Five in the file, and the dotyard command isn't there.
  assert_contains "$stderr" "doctor: 6 problems; to repair 1 of 6, run: dotyard doctor fix"
}

@test "doctor doesn't show a password in a line with a mistake, or log it" {
  # The section, and a line in it with a mistake.
  local -a sections_and_lines=(
    "[[fd.clone]]" "me:secret-word@example.com/x.git = ~/x"
    "[[repos]]" "me:secret-word@example.com:x.git=~/x"
    "[[settings]]" "me:secret-word@example.com = x"
    "[[repos]]" "o/r = https:/me:secret-word@example.com"
    "[[repos]]" "o/r = me:p@secret-word@example.com"
    "[[packages]]" "apt = htop me:secret-word@example.com"
    "[[tools]]" "[[me:secret-word@example.com]]"
    "[[tools]]" "[[ me:secret-word more@example.com ]]"
  )
  local number
  for ((number = 0; number < ${#sections_and_lines[@]}; number += 2)); do
    write_config_file "${sections_and_lines[number]}" "${sections_and_lines[number + 1]}"
    run --separate-stderr dotyard doctor
    assert_exit_code 1
    assert_contains "$stderr" "dotyard.conf:2: \"***@example.com"
    assert_not_contains "$output$stderr" "secret-word"
    assert_not_contains "$(cat "$JOURNAL" "$FAKE_HOME/.local/state/dotyard/dotyard.log")" "secret-word"
  done
}

@test "doctor has nothing to say about a good dotyard.conf" {
  write_config_file "# mine" "[[settings]]" "repo = $DOTFILES_REPO" "shell = bash" "[[required]]" "[[tools]]"
  run --separate-stderr dotyard doctor
  assert_not_contains "$stderr" "dotyard.conf"
  assert_contains "$output" "dotyard.conf: 0 required"
}

@test "doctor asks about a name that can be a typing mistake" {
  mkdir -p "$FAKE_HOME/.config/dotyard/hooks"
  echo "true" >"$FAKE_HOME/.config/dotyard/hooks/hook-tool.sh"
  "$FAKE_MACHINE/commands/apt" -o none install -y installed-tool
  "$FAKE_MACHINE/commands/brew" install installed-tool
  # bat has only a manifest, and starship is in the repo.
  write_config_file "[[required]]" "gitt" "bat" "[[tools]]" "starship" "hook-tool" \
    "installed-tool" "section-tool" "sttarship" "[[section-tool.package]]" "apt = other" "brew = other"
  run --separate-stderr dotyard doctor
  assert_contains "$stderr" "[WARN] ~/.config/dotyard/dotyard.conf:2: \"gitt\": dotyard doesn't know this tool, so link installs the package with that name. Is it a typing mistake?"
  assert_contains "$stderr" "dotyard.conf:9: \"sttarship\": dotyard doesn't know"
  assert_same_text 2 "$(grep -c "doesn't know this tool" <<<"$stderr")"
}

@test "a name that no tool can have doesn't stop the other tools" {
  write_config_file "[[tools]]" "wrong/name" "starship"
  run --separate-stderr dotyard status
  assert_exit_code 0
  run --separate-stderr dotyard link git
  assert_exit_code 0
}

# Checks that no command changes anything while something else is in the place of
# dotyard.conf, and that doctor says what it is.
# Argument 1: what doctor has to say.
assert_unusable_config_is_reported() {
  local expected_message="$1" files_before arguments
  files_before="$(describe_home_and_repo)"
  for arguments in "unlink git" "unlink git --dry-run" "link starship" status; do
    # Not quoted on purpose: every word is an argument.
    # shellcheck disable=SC2086
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_same_text "$CONFIG_ERROR_MESSAGE" "$stderr"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "$expected_message"
}

@test "with a broken link as dotyard.conf, nothing changes" {
  dotyard link --required git
  rm "$DOTYARD_CONFIG_FILE"
  ln -s "$FAKE_HOME/gone.conf" "$DOTYARD_CONFIG_FILE"
  assert_unusable_config_is_reported "dotyard.conf is a broken link"
  assert_nothing_at "$FAKE_HOME/gone.conf"
}

@test "with a folder as dotyard.conf, nothing changes" {
  dotyard link --required git
  rm "$DOTYARD_CONFIG_FILE"
  mkdir "$DOTYARD_CONFIG_FILE"
  assert_unusable_config_is_reported "dotyard.conf isn't a file"
}

@test "without a dotyard.conf that can be written, nothing is removed" {
  dotyard link --required git
  # A link to nothing in place of the folder, so the first file can't be made.
  rm -r "$FAKE_HOME/.config/dotyard"
  ln -s "$FAKE_HOME/gone" "$FAKE_HOME/.config/dotyard"
  run --separate-stderr dotyard unlink git
  assert_exit_code 1
  assert_contains "$stderr" "couldn't write ~/.config/dotyard/dotyard.conf"
  assert_linked_to_repo "$FAKE_HOME/.gitconfig" git/gitconfig
}

# Makes a hook for starship that adds a line at the end of dotyard.conf, as a user
# can do while dotyard runs. The hook runs before dotyard adds starship.
# Argument 1: the line.
create_hook_that_edits_config() {
  local hooks_folder="$FAKE_HOME/.config/dotyard/hooks"
  mkdir "$hooks_folder"
  echo "echo '$1' >>'$DOTYARD_CONFIG_FILE'" >"$hooks_folder/starship.sh"
  # dotyard only runs a hook that nobody else can write to.
  chmod -R go-w "$FAKE_HOME/.config/dotyard"
}

@test "a tool the user adds during a run stays in dotyard.conf" {
  dotyard link --required git
  # The last section of the file is [[tools]].
  create_hook_that_edits_config fd
  run --separate-stderr dotyard link starship
  assert_exit_code 0
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd starship" "$(tools_in_config tools)"
}

@test "a mistake the user makes during a run is shown, and nothing is lost" {
  dotyard link --required git
  local config_before
  config_before="$(cat "$DOTYARD_CONFIG_FILE")"
  create_hook_that_edits_config "[[tools]"
  run --separate-stderr dotyard link starship
  assert_exit_code 1
  assert_contains "$stderr" "dotyard.conf has an error in it now"
  assert_file_text "$DOTYARD_CONFIG_FILE" "$config_before
[[tools]"
}

# Makes dotyard.conf get one more line at the end while dotyard looks at what is
# installed: the first call of a package manager writes it.
# Argument 1: the line.
create_package_manager_that_edits_config() {
  local command_name
  mkdir "$FAKE_MACHINE/real-commands"
  # dpkg-query on Linux, brew on macOS.
  for command_name in dpkg-query brew; do
    mv "$FAKE_MACHINE/commands/$command_name" "$FAKE_MACHINE/real-commands/$command_name"
    cat >"$FAKE_MACHINE/commands/$command_name" <<EOF
#!/bin/sh
if mkdir '$FAKE_MACHINE/config-is-edited' 2>/dev/null; then
  echo '$1' >>'$DOTYARD_CONFIG_FILE'
fi
exec '$FAKE_MACHINE/real-commands/$command_name' "\$@"
EOF
    chmod 755 "$FAKE_MACHINE/commands/$command_name"
  done
}

@test "a line the user adds while dotyard looks at the installed tools stays" {
  # git is installed and not in the file, so dotyard has something to add.
  write_config_file "[[tools]]" "fd" "[[required]]"
  create_package_manager_that_edits_config starship
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_contains "$output" "dotyard.conf: added (installed here): git"
  assert_same_text "starship" "$(tools_in_config required)"
  assert_same_text "fd git" "$(tools_in_config tools)"
}

@test "an installed tool that the user makes required during a run isn't added twice" {
  write_config_file "[[tools]]" "fd" "[[required]]"
  create_package_manager_that_edits_config git
  run --separate-stderr dotyard link fd
  assert_exit_code 0
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd" "$(tools_in_config tools)"
}

# ─── What an older dotyard did for themes ───────────────────────────────

@test "a theme line from an older dotyard is ignored, and doctor says that it can go" {
  write_config_file "[[settings]]" "theme = sea" "shell = bash" "[[tools]]" "fd"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "" "$stderr"
  # Changing another setting leaves the line alone, and adds one above it.
  run --separate-stderr dotyard config set backup_suffix .old
  assert_exit_code 0
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "theme = sea"
  run --separate-stderr dotyard config print
  assert_exit_code 0
  assert_not_contains "$output" "theme"
  run --separate-stderr dotyard doctor
  assert_same_text "1" "$(grep -c "dotyard doesn't do themes any more" <<<"$output$stderr")"
  assert_contains "$output$stderr" "dotyard.conf:3: \"theme = sea\": dotyard doesn't do themes any more, so this line can go"
}

@test "the theme in an old config.yml is left out" {
  create_old_dotyard_config
  printf 'settings:\n  theme: sea\n  shell: bash\ntools: [git]\n' >"$OLD_DOTYARD_CONFIG"
  run --separate-stderr dotyard link git
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_contains "$output" "left out the theme setting: dotyard doesn't do themes any more"
  assert_not_contains "$(cat "$DOTYARD_CONFIG_FILE")" "theme"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "shell = bash"
}
