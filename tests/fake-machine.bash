# Makes a fake machine for one test: an empty home, a copy of the test
# dotfiles repo, and pretend commands. Also has the functions that run dotyard
# on it and check the result. Every .bats file loads this.
#
# The tests only use dotyard's command line and look at the files, output and
# exit code. They never call its functions, so its code can change freely. The
# one exception is list_commands, for tests that go through every command.
#
# Settings, from the environment:
#   DOTYARD_BIN   the dotyard file to test. Default: a fresh scripts/build.
#   TEST_BASH     the Bash that runs dotyard. Default: bash.
#   TEST_TOOLS    where tests/install-test-tools put yq.
#
# In bats, "run" puts a command's exit code in $status, its stdout in $output
# and, with --separate-stderr, its stderr in $stderr.

bats_require_minimum_version 1.5.0

TESTS_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_FOLDER="$(dirname "$TESTS_FOLDER")"
TEST_BASH="${TEST_BASH:-bash}"
TEST_TOOLS="${TEST_TOOLS:-/opt/test-tools}"

source "$TESTS_FOLDER/require-container.bash"

# ─── Making the fake machine ────────────────────────────────────────────

# Copies the dotyard to test into a folder, always under the name dotyard,
# because dotyard links to its own file by that name. The manifests go next to
# it, as in a release.
# Argument 1: the folder.
# Sets: TESTING_LAUNCHER, true when the file only works next to its src/.
copy_dotyard_to_test() {
  local destination_folder="$1"
  # One build is enough for all tests of a run.
  local built_program="$BATS_RUN_TMPDIR/built-dotyard"
  TESTING_LAUNCHER=false
  if [[ -n ${DOTYARD_BIN:-} ]]; then
    cp "$DOTYARD_BIN" "$destination_folder/dotyard"
    # The dotyard file in the repo loads the rest of its code from src/.
    if [[ -f $(dirname "$DOTYARD_BIN")/src/modules.list ]]; then
      TESTING_LAUNCHER=true
      cp -R "$(dirname "$DOTYARD_BIN")/src" "$destination_folder/src"
    fi
  else
    if [[ ! -f $built_program ]]; then
      "$PROJECT_FOLDER/scripts/build" --output "$built_program" >/dev/null
    fi
    cp "$built_program" "$destination_folder/dotyard"
  fi
  chmod 755 "$destination_folder/dotyard"
  cp -R "$PROJECT_FOLDER/manifests" "$destination_folder/manifests"
  # The project can be mounted read-only; bats has to remove the copy.
  chmod -R u+w "$destination_folder/manifests"
}

# Copies the test dotfiles repo and makes it a git repo with one commit.
# Argument 1: the folder to make.
create_dotfiles_repo() {
  local repo_folder="$1"
  cp -R "$TESTS_FOLDER/fixtures/dotfiles" "$repo_folder"
  # The project can be mounted read-only; the copy has to be writable.
  chmod -R u+w "$repo_folder"
  # --template= leaves out git's example hooks: fewer files to compare.
  git init --quiet --template= "$repo_folder"
  git -C "$repo_folder" add .
  commit_in_repo "$repo_folder" "feat: first test commit"
  # dotyard update uses the repo's tags to say which release a pull brought.
  git -C "$repo_folder" tag v1.2.3
}

# Commits everything that is staged, under a made-up name.
# Argument 1: the repo folder. Argument 2: the commit message.
commit_in_repo() {
  git -C "$1" -c user.name=Tester -c user.email=tester@example.com \
    -c commit.gpgsign=false commit --quiet -m "$2"
}

# Works out where everything of the fake machine is. Makes nothing.
# Sets: FAKE_MACHINE, FAKE_HOME, DOTFILES_REPO, DOTYARD_PROGRAM, COMMAND_LOG,
#       JOURNAL, DOTYARD_CONFIG_FILE, FAKE_PATH and
#       EXTRA_ENVIRONMENT.
set_fake_machine_paths() {
  # The real path: on macOS the temporary folder is behind a link.
  FAKE_MACHINE="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/fake-machine"
  FAKE_HOME="$FAKE_MACHINE/home"
  DOTFILES_REPO="$FAKE_MACHINE/dotfiles"
  DOTYARD_PROGRAM="$FAKE_MACHINE/program/dotyard"
  COMMAND_LOG="$FAKE_MACHINE/command-log"
  # What the pretend logger was called with, one line per call.
  JOURNAL="$FAKE_MACHINE/journal"
  DOTYARD_CONFIG_FILE="$FAKE_HOME/.config/dotyard/dotyard.conf"

  # The pretend commands come first, so they hide the real ones.
  FAKE_PATH="$FAKE_MACHINE/commands:$FAKE_MACHINE/installed-programs"
  FAKE_PATH="$FAKE_PATH:$TEST_TOOLS/yq:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

  # A test can add variables here, as NAME=value.
  EXTRA_ENVIRONMENT=()
}

# Makes the whole fake machine in this test's own folder, which bats removes.
# Sets the same variables as set_fake_machine_paths.
create_fake_machine() {
  set_fake_machine_paths
  mkdir -p "$FAKE_HOME/.config/dotyard" "$FAKE_HOME/.local/state" "$FAKE_MACHINE/program" \
    "$FAKE_MACHINE/commands" "$FAKE_MACHINE/installed-packages" "$FAKE_MACHINE/installed-programs"
  touch "$COMMAND_LOG" "$FAKE_MACHINE/old-variables-log" "$JOURNAL"

  local command_name
  for command_name in apt apt-get apt-cache apt-mark dpkg dpkg-query brew; do
    ln -s "$TESTS_FOLDER/fake-commands/package-manager" "$FAKE_MACHINE/commands/$command_name"
  done
  ln -s "$TESTS_FOLDER/fake-commands/sudo" "$FAKE_MACHINE/commands/sudo"
  # Without a release from fake-release.bash, dotyard has no release yet.
  ln -s "$TESTS_FOLDER/fake-commands/curl-for-dotyard-releases" "$FAKE_MACHINE/commands/curl"
  # Every test gets this one, so that none can write to a real journal.
  ln -s "$TESTS_FOLDER/fake-commands/logger" "$FAKE_MACHINE/commands/logger"

  copy_dotyard_to_test "$FAKE_MACHINE/program"
  # These give the three tools of the test repo a mix of links: files, a file in a
  # folder and a whole folder.
  cp "$TESTS_FOLDER"/fixtures/manifests/*.conf "$FAKE_MACHINE/program/manifests/"
  create_dotfiles_repo "$DOTFILES_REPO"
}

# Makes a pretend cargo that writes its calls in the command log.
create_fake_cargo() {
  cat >"$FAKE_MACHINE/commands/cargo" <<'EOF'
#!/bin/sh
# A pretend cargo. The package name is the last word, and its program too.
fake_machine="$(dirname "$0")/.."
echo "cargo $*" >>"$fake_machine/command-log"
case "$1 $2" in
  "install --list")
    for package_path in "$fake_machine"/cargo-packages/*; do
      echo "$(basename "$package_path") v1.0:"
    done
    ;;
  install*)
    mkdir -p "$fake_machine/cargo-packages"
    touch "$fake_machine/cargo-packages/$2"
    printf '#!/bin/sh\necho 1.0\n' >"$fake_machine/installed-programs/$2"
    chmod 755 "$fake_machine/installed-programs/$2"
    ;;
  uninstall*) rm "$fake_machine/installed-programs/$2" "$fake_machine/cargo-packages/$2" ;;
esac
EOF
  chmod 755 "$FAKE_MACHINE/commands/cargo"
}

# ─── Running dotyard ────────────────────────────────────────────────────

# Runs dotyard on the fake machine, without a terminal to ask questions on.
# env -i starts from an empty environment, so nothing of the real one, such
# as XDG_CONFIG_HOME, can lead dotyard to a real folder.
# Arguments: the ones for dotyard.
dotyard() {
  env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" DOTYARD_REPO="$DOTFILES_REPO" \
    TERM=dumb LANG=C "${EXTRA_ENVIRONMENT[@]}" \
    "$TEST_BASH" "$DOTYARD_PROGRAM" "$@" </dev/null
}

# Runs dotyard on a terminal and types one answer. On a terminal stdout and
# stderr can't be told apart, so both end up in $output. With a path in OUTPUT_FILE,
# both go to that file, and $output only has what dotyard shows on the terminal itself.
# Argument 1: the answer to type. The rest: the arguments for dotyard.
dotyard_with_answer() {
  local typed_answer="$1"
  shift
  printf '%s\n' "$typed_answer" | run_dotyard_on_terminal "$@"
}

# Runs dotyard on a terminal, types an answer, and presses Ctrl-C once dotyard is at a
# question. Pressed too early, it would stop dotyard before it gets there.
# Argument 1: the answer to type first. Argument 2: a text that dotyard writes in its
# log just before the question. The rest: the arguments for dotyard.
dotyard_with_ctrl_c() {
  local typed_answer="$1" text_before_question="$2"
  local log_file="$FAKE_HOME/.local/state/dotyard/dotyard.log"
  shift 2
  rm -f "$log_file"
  {
    printf '%s' "$typed_answer"
    # At most 20 seconds.
    for _ in {1..100}; do
      if grep -qF "$text_before_question" "$log_file" 2>/dev/null; then
        break
      fi
      sleep 0.2
    done
    # The question itself comes right after that text.
    sleep 1
    printf '\003'
  } | run_dotyard_on_terminal "$@"
}

# Runs dotyard on a terminal that types what it reads from stdin.
# Arguments: the ones for dotyard.
run_dotyard_on_terminal() {
  local command_line
  # "script" takes one line of shell code. %q quotes each word for it.
  command_line="$(printf '%q ' env -i HOME="$FAKE_HOME" PATH="$FAKE_PATH" \
    DOTYARD_REPO="$DOTFILES_REPO" TERM=dumb LANG=C "${EXTRA_ENVIRONMENT[@]}" \
    "$TEST_BASH" "$DOTYARD_PROGRAM" "$@")"
  if [[ -n ${OUTPUT_FILE:-} ]]; then
    command_line+="$(printf '>%q 2>&1' "$OUTPUT_FILE")"
  fi
  # -q: no messages of its own. -e: dotyard's exit code. -c: what to run.
  script -q -e -c "$command_line" /dev/null
}

# Skips a test that needs a terminal on macOS, whose "script" command takes
# other options.
skip_without_terminal_support() {
  if [[ $(uname -s) == Darwin ]]; then
    skip "typing answers isn't supported on macOS yet"
  fi
}

# Skips a test that is about Linux only. macOS runs the same tests with brew,
# and has no journal.
skip_on_macos() {
  if [[ $(uname -s) == Darwin ]]; then
    skip "this is about Linux only"
  fi
}

# ─── Checking the result ────────────────────────────────────────────────
# Functions instead of [[ ]]: Bash 3.2 doesn't stop a test at a [[ ]] that is
# false, so such a check would do nothing there.

# Fails the test, and shows what dotyard did.
# Argument 1: what is wrong.
fail_test() {
  printf '%s\nexit code: %s\nstdout:\n%s\nstderr:\n%s\n' \
    "$1" "${status:-}" "${output:-}" "${stderr:-}" >&2
  return 1
}

# Checks the exit code of the last "run". Argument 1: the expected one.
assert_exit_code() {
  if [[ $status -ne $1 ]]; then
    fail_test "expected exit code $1"
  fi
}

# Checks that two texts are the same.
# Argument 1: the expected text. Argument 2: the real one.
assert_same_text() {
  if [[ $1 != "$2" ]]; then
    fail_test "expected:
$1
but got:
$2"
  fi
}

# Checks that a text has another text in it.
# Argument 1: the whole text. Argument 2: the part to look for.
assert_contains() {
  if [[ $1 != *"$2"* ]]; then
    fail_test "expected to find: $2"
  fi
}

# Checks that a text doesn't have another text in it.
# Argument 1: the whole text. Argument 2: the part that must not be there.
assert_not_contains() {
  if [[ $1 == *"$2"* ]]; then
    fail_test "expected not to find: $2"
  fi
}

# Checks that a path is a link to a file or folder in the dotfiles repo.
# Argument 1: the path. Argument 2: the target, as a path in config/.
assert_linked_to_repo() {
  if [[ ! -L $1 || $(readlink "$1") != "$DOTFILES_REPO/config/$2" ]]; then
    fail_test "expected $1 to be a link to config/$2 in the repo"
  fi
}

# Checks that there is nothing at a path, not even a broken link.
# Argument 1: the path.
assert_nothing_at() {
  if [[ -e $1 || -L $1 ]]; then
    fail_test "expected nothing at $1"
  fi
}

# Checks the text in a file. Argument 1: the file. Argument 2: its whole text.
assert_file_text() {
  if [[ ! -f $1 ]]; then
    fail_test "expected a file at $1"
  fi
  assert_same_text "$2" "$(cat "$1")"
}

# Checks that git sees no change in the dotfiles repo.
assert_repo_unchanged() {
  assert_same_text "" "$(git -C "$DOTFILES_REPO" status --porcelain)"
}

# Prints the names in one list of dotyard's dotyard.conf, with a space between.
# Argument 1: the list, tools or required.
tools_in_config() {
  awk -v section="[[$1]]" '
    /^\[\[/ { in_section = ($0 == section); next }
    in_section && NF && !/^#/ { printf "%s%s", separator, $0; separator = " " }
  ' "$DOTYARD_CONFIG_FILE"
}

# Prints one line for every file, folder and link in the home and the repo,
# with permissions and a checksum. The same text before and after a command
# means that it changed nothing. dotyard's own log folder is left out: every
# run is logged, a dry run too.
describe_home_and_repo() {
  local path permissions
  find "$FAKE_HOME" "$DOTFILES_REPO" ! -path "$FAKE_HOME/.local/state/dotyard*" |
    LC_ALL=C sort | while IFS= read -r path; do
    permissions="$(ls -ld "$path" | cut -c1-10)"
    if [[ -L $path ]]; then
      echo "$permissions $path -> $(readlink "$path")"
    elif [[ -f $path ]]; then
      echo "$permissions $path $(cksum <"$path")"
    else
      echo "$permissions $path"
    fi
  done
}
