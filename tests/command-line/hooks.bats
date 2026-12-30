#!/usr/bin/env bats
#
# The hooks in hooks/, each run on its own the way dotyard runs them. These
# tests are about the user's files: a hook must never lose one.

load ../fake-machine

setup() {
  create_fake_machine
  AETHER_FOLDER="$FAKE_HOME/.config/aether"
  REPO_AETHER_FOLDER="$DOTFILES_REPO/config/aether"
}

# Runs one hook with the environment dotyard gives it.
# Argument 1: the hook's name. Argument 2: the platform. Argument 3: the
# dotyard command, link or update. The rest: the arguments for the hook.
run_hook() {
  local hook_name="$1" platform="$2" command_name="$3"
  shift 3
  env -i HOME="$FAKE_HOME" PATH="$FAKE_HOME/.local/bin:$FAKE_PATH" LANG=C \
    DOTYARD_REPO="$DOTFILES_REPO" DOTYARD_PLATFORM="$platform" \
    DOTYARD_COMMAND="$command_name" DOTYARD_TOOL="$hook_name" PKG_MANAGER=apt \
    "$TEST_BASH" "$PROJECT_FOLDER/hooks/$hook_name.sh" "$@" </dev/null
}

# Makes a program that prints one line, whatever it is asked.
# Argument 1: its path. Argument 2: the line.
create_pretend_program() {
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\necho "%s"\n' "$2" >"$1"
  chmod 755 "$1"
}

# ─── bash ───────────────────────────────────────────────────────────────

# Links ~/.profile to the repo, as manifests/bash.conf does.
link_profile_to_repo() {
  mkdir -p "$DOTFILES_REPO/config/shell"
  echo "# my profile" >"$DOTFILES_REPO/config/shell/profile"
  ln -s "$DOTFILES_REPO/config/shell/profile" "$FAKE_HOME/.profile"
}

@test "bash hook keeps a .bash_profile that only looks like the OS's own" {
  local own_line='export API_URL=https://example.com; . ~/.bashrc'
  link_profile_to_repo
  echo "$own_line" >"$FAKE_HOME/.bash_profile"
  run --separate-stderr run_hook bash debian link
  assert_exit_code 0
  assert_nothing_at "$FAKE_HOME/.bash_profile"
  assert_file_text "$FAKE_HOME/.bash_profile.bak" "$own_line"
  assert_contains "$output" "next: look in ~/.bash_profile.bak"
}

@test "bash hook never overwrites an older .bash_profile.bak" {
  link_profile_to_repo
  echo ". ~/.bashrc" >"$FAKE_HOME/.bash_profile"
  echo "older" >"$FAKE_HOME/.bash_profile.bak"
  run --separate-stderr run_hook bash debian link
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.bash_profile" ". ~/.bashrc"
  assert_file_text "$FAKE_HOME/.bash_profile.bak" "older"
  assert_contains "$output" "next:"
}

# ─── aether ─────────────────────────────────────────────────────────────

# Puts a settings.json in the repo and another one on this machine.
# Argument 1: the repo's text. Argument 2: this machine's text.
create_aether_settings() {
  # Already installed, so the hook only looks at its files.
  create_pretend_program "$FAKE_MACHINE/installed-programs/aether" "aether"
  mkdir -p "$AETHER_FOLDER" "$REPO_AETHER_FOLDER"
  echo "$1" >"$REPO_AETHER_FOLDER/settings.json"
  echo "$2" >"$AETHER_FOLDER/settings.json"
}

@test "aether hook, first run: the repo wins and this machine's file is kept" {
  create_aether_settings '{"from": "repo"}' '{"from": "machine"}'
  run --separate-stderr run_hook aether debian link
  assert_exit_code 0
  assert_file_text "$REPO_AETHER_FOLDER/settings.json" '{"from": "repo"}'
  assert_file_text "$AETHER_FOLDER/settings.json" '{"from": "repo"}'
  assert_file_text "$AETHER_FOLDER/settings.json.bak" '{"from": "machine"}'
}

@test "aether hook, first run with an older .bak: changes nothing" {
  create_aether_settings '{"from": "repo"}' '{"from": "machine"}'
  echo "older" >"$AETHER_FOLDER/settings.json.bak"
  run --separate-stderr run_hook aether debian link
  assert_exit_code 0
  assert_file_text "$REPO_AETHER_FOLDER/settings.json" '{"from": "repo"}'
  assert_file_text "$AETHER_FOLDER/settings.json" '{"from": "machine"}'
  assert_file_text "$AETHER_FOLDER/settings.json.bak" "older"
  assert_contains "$output" "next:"
}

@test "aether hook copies the side that changed over the other one" {
  create_aether_settings '{"version": 1}' '{"version": 1}'
  run_hook aether debian link
  echo '{"version": 2}' >"$AETHER_FOLDER/settings.json"
  run_hook aether debian link
  assert_file_text "$REPO_AETHER_FOLDER/settings.json" '{"version": 2}'
  echo '{"version": 3}' >"$REPO_AETHER_FOLDER/settings.json"
  run_hook aether debian link
  assert_file_text "$AETHER_FOLDER/settings.json" '{"version": 3}'
}

@test "aether hook changes nothing when both sides changed" {
  create_aether_settings '{"version": 1}' '{"version": 1}'
  run_hook aether debian link
  echo '{"from": "repo"}' >"$REPO_AETHER_FOLDER/settings.json"
  echo '{"from": "machine"}' >"$AETHER_FOLDER/settings.json"
  # Twice: the first run must not remember one side as the synced one.
  run_hook aether debian link
  run --separate-stderr run_hook aether debian link
  assert_exit_code 0
  assert_file_text "$REPO_AETHER_FOLDER/settings.json" '{"from": "repo"}'
  assert_file_text "$AETHER_FOLDER/settings.json" '{"from": "machine"}'
  assert_contains "$output" "next: settings.json changed both"
}

# Puts a blueprint in the repo and a different one, with the same name, on this
# machine. Sets: MACHINE_BLUEPRINT, the path of the one on this machine.
create_different_blueprints() {
  create_aether_settings '{"version": 1}' '{"version": 1}'
  MACHINE_BLUEPRINT="$AETHER_FOLDER/blueprints/night.json"
  mkdir -p "$AETHER_FOLDER/blueprints" "$REPO_AETHER_FOLDER/blueprints"
  echo '{"from": "repo"}' >"$REPO_AETHER_FOLDER/blueprints/night.json"
  echo '{"from": "machine"}' >"$MACHINE_BLUEPRINT"
}

@test "aether hook keeps a changed blueprint before replacing it" {
  create_different_blueprints
  run --separate-stderr run_hook aether debian link
  assert_exit_code 0
  assert_file_text "$MACHINE_BLUEPRINT" '{"from": "repo"}'
  assert_file_text "$MACHINE_BLUEPRINT.bak" '{"from": "machine"}'
  assert_file_text "$REPO_AETHER_FOLDER/blueprints/night.json" '{"from": "repo"}'
}

@test "aether hook leaves a changed blueprint alone when there is an older .bak" {
  create_different_blueprints
  echo "older" >"$MACHINE_BLUEPRINT.bak"
  run --separate-stderr run_hook aether debian link
  assert_exit_code 0
  assert_file_text "$MACHINE_BLUEPRINT" '{"from": "machine"}'
  assert_file_text "$MACHINE_BLUEPRINT.bak" "older"
  assert_contains "$output" "next: ~/.config/aether/blueprints/night.json"
}

@test "aether hook stops when a changed blueprint can't be backed up" {
  create_different_blueprints
  # A cp that fails for backups only. It comes before the real one in PATH.
  mkdir -p "$FAKE_HOME/.local/bin"
  cat >"$FAKE_HOME/.local/bin/cp" <<'EOF'
#!/bin/sh
case "$*" in
  *.bak) echo "cp: no space left" >&2; exit 1 ;;
esac
exec /bin/cp "$@"
EOF
  chmod 755 "$FAKE_HOME/.local/bin/cp"
  run --separate-stderr run_hook aether debian link
  assert_exit_code 1
  assert_contains "$stderr" "cp: no space left"
  assert_file_text "$MACHINE_BLUEPRINT" '{"from": "machine"}'
}

@test "aether hook, dry run: a changed blueprint stays and gets no .bak" {
  create_different_blueprints
  run --separate-stderr run_hook aether debian link --dry-run
  assert_exit_code 0
  assert_file_text "$MACHINE_BLUEPRINT" '{"from": "machine"}'
  assert_nothing_at "$MACHINE_BLUEPRINT.bak"
  assert_contains "$output" "dry run, would copy ~/.config/aether/blueprints/night.json"
}

# ─── superfile ──────────────────────────────────────────────────────────

# Makes a superfile release for the pretend curl, with a checksums file, and
# installs an older spf.
# Argument 1: the version its spf says it is. The release is always v2.0.0.
create_superfile_release() {
  local downloads_folder="$FAKE_MACHINE/downloads" archive_name processor
  if [[ $(uname -s) == Darwin ]]; then
    skip "the superfile hook is for Debian and Fedora only"
  fi
  processor="$(uname -m)"
  # uname and superfile use different names for the same processors.
  case "$processor" in
    x86_64) processor=amd64 ;;
    aarch64) processor=arm64 ;;
  esac
  archive_name="superfile-linux-v2.0.0-$processor"
  mkdir -p "$downloads_folder"
  echo "v2.0.0" >"$downloads_folder/latest-release-tag"
  create_pretend_program "$FAKE_MACHINE/dist/$archive_name/spf" "superfile version v$1"
  tar -czf "$downloads_folder/$archive_name.tar.gz" -C "$FAKE_MACHINE" dist
  (cd "$downloads_folder" && sha256sum "$archive_name.tar.gz" >superfile-v2.0.0-checksums.txt)
  # -f: takes the place of the pretend curl for dotyard's own releases.
  ln -sf "$TESTS_FOLDER/fake-commands/curl" "$FAKE_MACHINE/commands/curl"
  create_pretend_program "$FAKE_HOME/.local/bin/spf" "superfile version v1.0.0"
}

@test "superfile hook updates to the latest release" {
  create_superfile_release 2.0.0
  run --separate-stderr run_hook superfile debian update
  assert_exit_code 0
  assert_contains "$output" "updated v1.0.0 -> v2.0.0"
  assert_same_text "superfile version v2.0.0" "$("$FAKE_HOME/.local/bin/spf")"
}

@test "superfile hook refuses a download with a wrong checksum" {
  create_superfile_release 2.0.0
  echo "changed on the way" >>"$(echo "$FAKE_MACHINE"/downloads/*.tar.gz)"
  run --separate-stderr run_hook superfile debian update
  assert_exit_code 1
  assert_contains "$stderr" "checksum"
  assert_same_text "superfile version v1.0.0" "$("$FAKE_HOME/.local/bin/spf")"
}

@test "superfile hook fails when spf isn't the version it installed" {
  create_superfile_release 1.0.0
  run --separate-stderr run_hook superfile debian update
  assert_exit_code 1
  assert_contains "$stderr" "says it is 1.0.0"
  assert_not_contains "$output" "updated"
}

# ─── cspell ─────────────────────────────────────────────────────────────

@test "cspell hook installs into the home folder" {
  create_pretend_program "$FAKE_MACHINE/commands/npm" "pretend npm"
  run --separate-stderr run_hook cspell debian link --dry-run
  assert_exit_code 0
  assert_contains "$output" "npm install -g --prefix $FAKE_HOME/.local cspell"
}
