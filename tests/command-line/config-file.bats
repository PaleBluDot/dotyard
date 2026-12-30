#!/usr/bin/env bats
#
# dotyard's config.yml: where the first one comes from, and how it follows
# what is installed.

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
  assert_contains "$(cat "$DOTYARD_CONFIG_FILE")" "backup_suffix: .old"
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

@test "status and list write nothing, also when config.yml is out of date" {
  local files_before
  files_before="$(find "$FAKE_HOME" -name config.yml -o -name installed)"
  dotyard status
  dotyard status git
  dotyard list tools
  assert_same_text "$files_before" "$(find "$FAKE_HOME" -name config.yml -o -name installed)"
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
