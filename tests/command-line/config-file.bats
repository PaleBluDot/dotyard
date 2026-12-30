#!/usr/bin/env bats
#
# dotyard.conf: where the first one comes from, how it follows what is installed,
# and that the user's own lines in it are safe.

load ../fake-machine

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
  dotyard doctor git
  assert_same_text "git" "$(tools_in_config tools)"
  "$FAKE_MACHINE/commands/apt" -o none install -y starship
  dotyard doctor git
  assert_same_text "git starship" "$(tools_in_config tools)"
  "$FAKE_MACHINE/commands/apt" -o none remove -y starship
  dotyard doctor git
  assert_same_text "git" "$(tools_in_config tools)"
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
  # theme: my-theme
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

@test "lines of an old config.yml that dotyard doesn't understand are named" {
  create_old_dotyard_config
  cat >"$OLD_DOTYARD_CONFIG" <<'EOF'
settings:
  backup_suffix: .old
  colour: red
  theme: {dark: a, light: b}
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
    assert_contains "$stderr" "config.yml: don't understand line $line_number;"
  done
  assert_contains "$stderr" "skipped the setting colour"
  assert_same_text "git" "$(tools_in_config required)"
  assert_same_text "fd" "$(tools_in_config tools)"
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix = .old"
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

[[hooks]]
bash = off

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

[[hooks]]
bash = off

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
  for arguments in "unlink git" "link starship" "update" "link starship --dry-run"; do
    # Not quoted on purpose: every word is an argument.
    # shellcheck disable=SC2086
    run --separate-stderr dotyard $arguments
    assert_exit_code 1
    assert_contains "$stderr" "a [[section]] needs two brackets"
    assert_contains "$stderr" "correct ~/.config/dotyard/dotyard.conf first"
    assert_same_text "$files_before" "$(describe_home_and_repo)"
  done
  run --separate-stderr dotyard status
  assert_exit_code 0
  assert_contains "$stderr" "has mistakes in it"
  run --separate-stderr dotyard doctor
  assert_exit_code 1
  assert_contains "$stderr" "a [[section]] needs two brackets"
  # doctor may link the dotyard command, but the file stays as it is.
  assert_file_text "$DOTYARD_CONFIG_FILE" "$(cat "$FAKE_MACHINE/new-config")"
}
