#!/usr/bin/env bats
#
# The reader of .conf files, src/config/read-conf-file.sh, and the checks of each
# section in src/config/sections/. Unlike the other tests, these call the functions
# directly: scripts/check-manifests uses them too.

load ../fake-machine

setup() {
  set_fake_machine_paths
  mkdir -p "$FAKE_MACHINE"
  CONF_FILE="$FAKE_MACHINE/test.conf"
}

# Runs one function of the reader in the Bash to test, with the same strict
# settings as dotyard. Arguments: the function, and its arguments.
# READER_CHANGES can have code that runs first, such as a section without a check.
run_reader() {
  # shellcheck disable=SC2016  # the other Bash fills these in
  "$TEST_BASH" -c '
    set -euo pipefail
    for code_file in "$1"/read-conf-file.sh "$1"/sections/*.sh; do
      source "$code_file"
    done
    eval "${READER_CHANGES:-}"
    shift
    "$@"
  ' reader "$PROJECT_FOLDER/src/config" "$@"
}

# Reads CONF_FILE with "run", and puts a | between the parts of each line.
# Argument 1: the kind of file, manifest or settings.
read_test_file() {
  run --separate-stderr run_reader read_conf_file "$CONF_FILE" "$1"
  output="${output//$'\x1f'/|}"
}

# Checks that reading fails with exactly these mistakes.
# Argument 1: the kind of file. Argument 2: the mistakes, without the path.
assert_mistakes() {
  read_test_file "$1"
  assert_exit_code 1
  assert_same_text "$2" "${stderr//"$CONF_FILE:"/}"
}

# Prints a path with the home folder filled in. Argument 1: the path.
print_expanded_path() {
  # shellcheck disable=SC2016  # the other Bash fills these in
  HOME=/home/someone "$TEST_BASH" -c 'set -euo pipefail; source "$1"; expand_home_folder "$2"; echo "$FULL_PATH"' \
    reader "$PROJECT_FOLDER/src/config/sections/shared-checks.sh" "$1"
}

# ─── Reading ────────────────────────────────────────────────────────────

@test "conf file: a manifest with every section" {
  cat >"$CONF_FILE" <<'EOF'
# A comment.

[[tool]]
platforms = linux mac
[[package]]
pacman = one two
brew = -
[[command]]
apt = batcat
[[link]]
folder = ~/.config/example
[[link.mac]]
folder = ~/Library/Application Support/example
[[clone]]
owner/repo = $HOME/example
EOF
  read_test_file manifest
  assert_exit_code 0
  assert_same_text "" "$stderr"
  assert_same_text '3||tool|||
4||tool||platforms|linux mac
5||package|||
6||package||pacman|one two
7||package||brew|-
8||command|||
9||command||apt|batcat
10||link|||
11||link||folder|~/.config/example
12||link|mac||
13||link|mac|folder|~/Library/Application Support/example
14||clone|||
15||clone||owner/repo|$HOME/example' "$output"
}

@test "conf file: settings, lists of names, and tools with a dot in their name" {
  cat >"$CONF_FILE" <<'EOF'
[[settings]]
shell = zsh
[[required]]
git
[[tools]]
# a comment in a list
chromium-flags.conf
[[fd.package]]
brew = fd
[[espanso.link]]
folder = ~/one
[[chromium-flags.conf.link]]
folder = ~/two
[[chromium-flags.conf.link.mac]]
folder = ~/three
[[odd.link.mac.link.linux]]
folder = ~/four
[[tools.package]]
EOF
  read_test_file settings
  assert_exit_code 0
  assert_same_text '1||settings|||
2||settings||shell|zsh
3||required|||
4||required||git|
5||tools|||
7||tools||chromium-flags.conf|
8|fd|package|||
9|fd|package||brew|fd
10|espanso|link|||
11|espanso|link||folder|~/one
12|chromium-flags.conf|link|||
13|chromium-flags.conf|link||folder|~/two
14|chromium-flags.conf|link|mac||
15|chromium-flags.conf|link|mac|folder|~/three
16|odd.link.mac|link|linux||
17|odd.link.mac|link|linux|folder|~/four
18|tools|package|||' "$output"
}

@test "conf file: spaces, = and # in values, and spaces around everything" {
  printf '  [[ link ]]  \n\t my file.json  =   ~/My Files/a = b # c  \n  # comment\n' >"$CONF_FILE"
  read_test_file manifest
  assert_exit_code 0
  assert_same_text '1||link|||
2||link||my file.json|~/My Files/a = b # c' "$output"
}

@test "conf file: nothing in a value is run or filled in" {
  printf '%s\n' '[[link]]' 'folder = ~/$(touch hacked) `id` \n * $PATH "x"' >"$CONF_FILE"
  read_test_file manifest
  assert_exit_code 0
  assert_same_text '1||link|||
2||link||folder|~/$(touch hacked) `id` \n * $PATH "x"' "$output"
}

@test "conf file: no line break at the end, and Windows line endings" {
  printf '[[link]]\r\n\r\nfolder = ~/a b\r\nenv = ~/env' >"$CONF_FILE"
  read_test_file manifest
  assert_exit_code 0
  assert_same_text '1||link|||
3||link||folder|~/a b
4||link||env|~/env' "$output"
}

@test "conf file: an empty file has nothing in it, a missing one is an error" {
  touch "$CONF_FILE"
  read_test_file manifest
  assert_exit_code 0
  assert_same_text "" "$output$stderr"
  rm "$CONF_FILE"
  read_test_file manifest
  assert_exit_code 1
  assert_same_text "$CONF_FILE: can't be read" "$stderr"
}

@test "conf file: every mistake in a manifest has its line number" {
  cat >"$CONF_FILE" <<'EOF'
early = 1
[[tool]]
version = 1
just words
gui =
gui=true
gui = true
gui = true
[[link]
[[package]]
zypper = fd
[[links]]
skipped = because the section is wrong
[[link.beos]]
[[package.mac]]
[[fd.package]]
[[settings]]
EOF
  assert_mistakes manifest '1: early comes before the first [[section]]
3: unknown key version in [[tool]] (use one of: platforms priority gui command)
4: "just words" must be a [[section]], a "key = value" or a # comment
5: the = in "gui =" needs a space on both sides, and a value after it
6: the = in "gui=true" needs a space on both sides, and a value after it
8: gui is in [[tool]] twice; keep one of them
9: a [[section]] needs two brackets on both sides
11: unknown key zypper in [[package]] (use one of: pacman yay paru apt dnf brew winget choco scoop mise npm cargo)
12: unknown section [[links]] (use [[tool]], [[package]], [[command]], [[link]], [[clone]], or a link for one platform, such as [[link.mac]])
14: unknown section [[link.beos]] (use [[tool]], [[package]], [[command]], [[link]], [[clone]], or a link for one platform, such as [[link.mac]])
15: unknown section [[package.mac]] (use [[tool]], [[package]], [[command]], [[link]], [[clone]], or a link for one platform, such as [[link.mac]])
16: unknown section [[fd.package]] (use [[tool]], [[package]], [[command]], [[link]], [[clone]], or a link for one platform, such as [[link.mac]])
17: unknown section [[settings]] (use [[tool]], [[package]], [[command]], [[link]], [[clone]], or a link for one platform, such as [[link.mac]])'
  # The lines without a mistake are still there.
  assert_contains "$output" "7||tool||gui|true"
}

@test "conf file: every mistake in dotyard.conf has its line number" {
  cat >"$CONF_FILE" <<'EOF'
[[settings]]
colour = red
theme
[[tools]]
bat
bat = yes
git zsh
bat
git # mine
[[link]]
[[.link]]
EOF
  assert_mistakes settings '2: unknown key colour in [[settings]] (use one of: repo shell log_file backup_suffix check_for_updates password_manager keep_password_session)
3: "theme" must be a [[section]], a "key = value" or a # comment
6: [[tools]] takes one tool name on each line, and nothing else
7: [[tools]] takes one tool name on each line, and nothing else
8: bat is in [[tools]] twice; keep one of them
9: a comment needs its own line, not one after a tool name
10: unknown section [[link]] (use [[settings]], [[packages]], [[fonts]], [[repos]], [[required]], [[tools]], or a section of a tool'\''s manifest, such as [[fd.package]])
11: unknown section [[.link]] (use [[settings]], [[packages]], [[fonts]], [[repos]], [[required]], [[tools]], or a section of a tool'\''s manifest, such as [[fd.package]])'
}

@test "conf file: only ~ and \$HOME at the start become the home folder" {
  assert_same_text "/home/someone/a b" "$(print_expanded_path '~/a b')"
  assert_same_text "/home/someone/a" "$(print_expanded_path '$HOME/a')"
  assert_same_text "/home/someone" "$(print_expanded_path '~')"
  assert_same_text '/etc/~/$HOME' "$(print_expanded_path '/etc/~/$HOME')"
  assert_same_text '$HOMEWORK/a' "$(print_expanded_path '$HOMEWORK/a')"
  assert_same_text '~other/a' "$(print_expanded_path '~other/a')"
}

@test "conf file: lines after a broken section line are skipped" {
  cat >"$CONF_FILE" <<'EOF'
[[package]]
apt = fd-find
[[link]
brew = fd
[[tool]]
gui = true
EOF
  assert_mistakes manifest '3: a [[section]] needs two brackets on both sides'
  assert_same_text '1||package|||
2||package||apt|fd-find
5||tool|||
6||tool||gui|true' "$output"
}

@test "conf file: [[packages]] refuses mise and a -" {
  printf '%s\n' '[[packages]]' 'apt = -' 'brew = python@3.12' 'mise = node' >"$CONF_FILE"
  assert_mistakes settings "2: - isn't the name of a package
4: mise can't be in [[packages]]: it writes its list in its own config, which other machines can share"
  assert_contains "$output" "3||packages||brew|python@3.12"
}

@test "conf file: every section and every setting has its own check" {
  # shellcheck disable=SC2016  # the other Bash fills these in
  run "$TEST_BASH" -c '
    set -euo pipefail
    for code_file in "$1"/read-conf-file.sh "$1"/sections/*.sh; do
      source "$code_file"
    done
    for section in $CONF_MANIFEST_SECTIONS $CONF_SETTINGS_SECTIONS; do
      declare -F "check_line_of_section_$section" >/dev/null || echo "no check for [[$section]]"
    done
    for setting in $CONF_SETTINGS; do
      declare -F "check_setting_$setting" >/dev/null || echo "no check for the setting $setting"
    done
  ' reader "$PROJECT_FOLDER/src/config"
  assert_exit_code 0
  assert_same_text "" "$output"
}

@test "conf file: a section or a setting without a working check is a mistake" {
  local cant_check="dotyard can't check this line, because its function"
  export READER_CHANGES='
    CONF_SETTINGS_SECTIONS+=" gadgets animals"
    CONF_SETTINGS+=" colour size"
    check_line_of_section_animals() { return 1; }
    check_setting_size() { return 1; }
  '
  printf '%s\n' '[[gadgets]]' 'nerd = FiraCode' '[[animals]]' 'one = two' \
    '[[settings]]' 'colour = red' 'size = 3' 'shell = zsh' >"$CONF_FILE"
  assert_mistakes settings "2: $cant_check check_line_of_section_gadgets is missing; that is a mistake in dotyard
4: $cant_check check_line_of_section_animals failed; that is a mistake in dotyard
6: $cant_check check_setting_colour is missing; that is a mistake in dotyard
7: $cant_check check_setting_size failed; that is a mistake in dotyard"

  # config set refuses such a value with this function.
  run run_reader check_conf_value settings colour red
  assert_exit_code 1
  run run_reader check_conf_value settings shell zsh
  assert_exit_code 0
}

@test "conf file: a good package name keeps the mistake of an earlier one" {
  export READER_CHANGES='
    check_two_package_names() {
      LINE_MISTAKE=""
      find_package_name_mistake apt "wrong-"
      find_package_name_mistake apt good
      echo "$LINE_MISTAKE"
    }
  '
  run run_reader check_two_package_names
  assert_exit_code 0
  assert_same_text "a package name can't start or end with a dash: wrong-" "$output"
}

# ─── Changing a file ────────────────────────────────────────────────────

@test "conf file: changing one value keeps every other line" {
  printf '# mine\n[[settings]]\n  # log_file = old\nlog_file = ~/log\n\n[[fd.link]]\nlog_file = ~/fd' >"$CONF_FILE"
  run --separate-stderr run_reader set_conf_value "$CONF_FILE" settings log_file '~/a & b \ c'
  assert_exit_code 0
  assert_file_text "$CONF_FILE" '# mine
[[settings]]
  # log_file = old
log_file = ~/a & b \ c

[[fd.link]]
log_file = ~/fd'
}

@test "conf file: a new value goes under its section, or in a new one" {
  printf '[[settings]]\nshell = zsh\n' >"$CONF_FILE"
  run_reader set_conf_value "$CONF_FILE" settings backup_suffix .old
  run_reader set_conf_value "$CONF_FILE" fd.package brew fd
  assert_file_text "$CONF_FILE" '[[settings]]
backup_suffix = .old
shell = zsh

[[fd.package]]
brew = fd'
}

@test "conf file: a byte order mark is skipped, and stays when the file changes" {
  local byte_order_mark=$'\xef\xbb\xbf'
  printf '%s[[settings]]\nshell = zsh\n[[tools]]\nbat\n' "$byte_order_mark" >"$CONF_FILE"
  read_test_file settings
  assert_exit_code 0
  assert_same_text '1||settings|||
2||settings||shell|zsh
3||tools|||
4||tools||bat|' "$output"
  run_reader set_conf_value "$CONF_FILE" settings backup_suffix .old
  run_reader set_conf_names "$CONF_FILE" tools fd
  assert_file_text "$CONF_FILE" "${byte_order_mark}[[settings]]
backup_suffix = .old
shell = zsh
[[tools]]
fd"
  printf '%s# mine\n[[settings]]\n' "$byte_order_mark" >"$CONF_FILE"
  read_test_file settings
  assert_exit_code 0
}

@test "conf file: a value that doesn't fit on a line changes nothing" {
  printf '[[settings]]\nshell = zsh\n' >"$CONF_FILE"
  run --separate-stderr run_reader set_conf_value "$CONF_FILE" settings shell $'a\nb'
  assert_exit_code 1
  run --separate-stderr run_reader set_conf_value "$CONF_FILE" settings shell ""
  assert_exit_code 1
  assert_file_text "$CONF_FILE" '[[settings]]
shell = zsh'
}

@test "conf file: writing names sorts them and keeps the comments" {
  cat >"$CONF_FILE" <<'EOF'
[[required]]
git

[[tools]]
# Used here.
# Sorted.
zsh
# in the middle
bat

[[fd.package]]
brew = fd
EOF
  run_reader set_conf_names "$CONF_FILE" tools $'nvim\nbat\nespanso\nbat\n'
  # The second time changes nothing more.
  run_reader set_conf_names "$CONF_FILE" tools $'nvim\nbat\nespanso'
  assert_file_text "$CONF_FILE" '[[required]]
git

[[tools]]
# Used here.
# Sorted.
bat
espanso
nvim
# in the middle

[[fd.package]]
brew = fd'
}

@test "conf file: names in an empty, last or missing section" {
  printf '[[required]]\n[[tools]]' >"$CONF_FILE"
  run_reader set_conf_names "$CONF_FILE" required git
  run_reader set_conf_names "$CONF_FILE" tools bat
  assert_file_text "$CONF_FILE" '[[required]]
git
[[tools]]
bat'
  run_reader set_conf_names "$CONF_FILE" required ""
  assert_file_text "$CONF_FILE" '[[required]]
[[tools]]
bat'
  printf '[[settings]]\n' >"$CONF_FILE"
  run_reader set_conf_names "$CONF_FILE" tools bat
  assert_file_text "$CONF_FILE" '[[settings]]

[[tools]]
bat'
}

@test "conf file: a name that can't be read back changes nothing" {
  printf '[[tools]]\nbat\n' >"$CONF_FILE"
  run --separate-stderr run_reader set_conf_names "$CONF_FILE" tools $'fd\ntwo words'
  assert_exit_code 1
  assert_file_text "$CONF_FILE" '[[tools]]
bat'
}

@test "conf file: a file with a mistake in it isn't changed" {
  # The [[required]] line misses a bracket, so git and zsh look like tools.
  local text_with_mistake='[[tools]]
bat
[[required]
git
zsh
[[settings]]
shell = zsh'
  printf '%s\n' "$text_with_mistake" >"$CONF_FILE"
  run --separate-stderr run_reader set_conf_names "$CONF_FILE" tools $'bat\nfd'
  assert_exit_code 1
  assert_contains "$stderr" "$CONF_FILE:3: a [[section]] needs two brackets"
  assert_file_text "$CONF_FILE" "$text_with_mistake"
  run --separate-stderr run_reader set_conf_value "$CONF_FILE" settings shell fish
  assert_exit_code 1
  assert_contains "$stderr" "$CONF_FILE:3: a [[section]] needs two brackets"
  assert_file_text "$CONF_FILE" "$text_with_mistake"
}

@test "conf file: changing a file through a link keeps the link" {
  mkdir "$FAKE_MACHINE/real-files"
  printf '[[tools]]\nbat\n' >"$FAKE_MACHINE/real-files/real.conf"
  # A link to a link, the second one with a target in its own folder.
  ln -s real.conf "$FAKE_MACHINE/real-files/second-link.conf"
  ln -s "$FAKE_MACHINE/real-files/second-link.conf" "$CONF_FILE"
  run_reader set_conf_names "$CONF_FILE" tools fd
  assert_same_text "$FAKE_MACHINE/real-files/second-link.conf" "$(readlink "$CONF_FILE")"
  assert_same_text "real.conf" "$(readlink "$FAKE_MACHINE/real-files/second-link.conf")"
  assert_file_text "$FAKE_MACHINE/real-files/real.conf" '[[tools]]
fd'
}

@test "conf file: changing a file keeps its permissions and other files" {
  printf '[[tools]]\nbat\n' >"$CONF_FILE"
  chmod 600 "$CONF_FILE"
  echo "my own" >"$CONF_FILE.new"
  run_reader set_conf_names "$CONF_FILE" tools fd
  assert_file_text "$CONF_FILE" '[[tools]]
fd'
  assert_same_text "-rw-------" "$(ls -l "$CONF_FILE" | cut -c1-10)"
  assert_file_text "$CONF_FILE.new" "my own"
  # The temporary file is gone.
  assert_same_text 'test.conf
test.conf.new' "$(ls "$FAKE_MACHINE")"
}

@test "remove_conf_section removes one section and keeps everything else" {
  printf '%s\n' '# top' '' '[[bat.link]]' 'folder = ~/bat' '# my note' '' '[[tools]]' 'bat' >"$CONF_FILE"
  run --separate-stderr run_reader remove_conf_section "$CONF_FILE" bat.link
  assert_exit_code 0
  assert_file_text "$CONF_FILE" '# top
# my note

[[tools]]
bat'
}

@test "conf file: wrong values in dotyard.conf are mistakes" {
  cat >"$CONF_FILE" <<'EOF'
[[settings]]
check_for_updates = no
[[hooks]]
bash = off
[[fd.tool]]
gui = false
[[settings]]
shell = tcsh
backup_suffix = a/b
log_file = dotyard.log
password_manager = something
keep_password_session = yes
EOF
  assert_mistakes settings '2: check_for_updates must be true or false
3: unknown section [[hooks]] (use [[settings]], [[packages]], [[fonts]], [[repos]], [[required]], [[tools]], or a section of a tool'\''s manifest, such as [[fd.package]])
6: gui must be true, or left out
8: shell must be one of: zsh bash fish
9: backup_suffix can have only letters, numbers, ., _ and -, such as .bak
10: log_file must be the full path of a file, such as ~/dotyard.log
11: password_manager must be one of: none 1password
12: keep_password_session must be true or false'
}

@test "conf file: wrong values in a manifest are mistakes" {
  cat >"$CONF_FILE" <<'EOF'
[[tool]]
platforms = linux beos *
priority = low
command = two words
[[package]]
apt = -y
brew = - fd
dnf = fd*
yay = aur/fd
winget = -
[[link]]
folder = ~/.config
one = ~/a/../b
two = ~/a/
three = $HOME/good
../../four = ~/four
../five/six = /etc/good
[[clone]]
no-owner = ~/a
owner/repo = $HOME
git@example.com:a/b.git = ~/good
EOF
  assert_mistakes manifest '2: unknown platform: beos *
3: priority: only high exists
4: "two words" isn'"'"'t one command name
6: a package name can'"'"'t start or end with a dash: -y
7: - can'"'"'t be used together with package names
8: a package name can'"'"'t have *, ? or [ in it: fd*
9: put AUR packages under yay or paru, without aur/
12: "~/.config" is your home folder or ~/.config itself
13: "~/a/../b" can'"'"'t have //, . or .. in it, or a / at the end
14: "~/a/" can'"'"'t have //, . or .. in it, or a / at the end
16: "../../four" must be folder, a path in the tool'"'"'s folder, or ../<folder>/<path>
19: "no-owner" must be owner/repo or a full URL
20: "$HOME" must start with ~/, $HOME/ or /'
}

@test "conf file: which package names a package manager can have" {
  # Checks one name. Arguments: the package manager, the name, and refused or fine.
  assert_package_is() {
    printf '%s\n' '[[package]]' "$1 = $2" >"$CONF_FILE"
    read_test_file manifest
    if [[ $3 == refused ]]; then
      assert_exit_code 1
    else
      assert_exit_code 0
      assert_contains "$output" "2||package||$1|$2"
    fi
  }
  # apt would remove htop.
  assert_package_is apt 'htop-' refused
  assert_package_is apt 'fd htop-' refused
  assert_package_is apt 'g++' fine
  assert_package_is apt './fd.deb' refused
  assert_package_is dnf 'https://example.com/fd.rpm' refused
  assert_package_is dnf '@development' refused
  assert_package_is brew 'my-tap/tools/fd' fine
  local npm_name
  for npm_name in 'cspell' 'JSONStream' '@owner/fd' 'fd@1.2.3-beta.1' '@owner/fd@2'; do
    assert_package_is npm "$npm_name" fine
  done
  # npm would install these from a folder, a file or a git repo.
  for npm_name in '.' './fd' '../fd' '/opt/fd' 'owner/fd' 'git@example.com:owner/fd' 'github:owner/fd' \
    'fd@./folder' 'fd@..' 'fd@owner/repo' 'fd.tgz' 'fd.TGZ' 'fd@1.tgz' 'fd.tar' 'fd.tar.gz' '@owner' 'fd@' 'fd@latest'; do
    assert_package_is npm "$npm_name" refused
  done
  assert_package_is mise 'github:owner/repo[asset_pattern=*.AppImage,bin=masscode]' fine
  assert_package_is mise 'github:owner/*' refused
  assert_package_is mise 'github:owner/repo[bin=$x]' refused
  assert_package_is brew 'fd[bin=fd]' refused
  assert_package_is apt 'libc6:i386' fine
  # For apt, this is a whole group.
  assert_package_is apt 'standard^' refused

  local manager
  for manager in pacman yay paru apt dnf winget choco cargo; do
    assert_package_is "$manager" '@development' refused
    assert_package_is "$manager" 'python@3.12' refused
    assert_package_is "$manager" 'folder/fd' refused
    assert_package_is "$manager" 'https://example.com/fd' refused
  done
  for manager in brew scoop; do
    assert_package_is "$manager" './fd.rb' refused
    assert_package_is "$manager" '../fd.rb' refused
    assert_package_is "$manager" '/opt/fd.rb' refused
    assert_package_is "$manager" 'python@3.12' fine
    assert_package_is "$manager" 'folder/fd' fine
    assert_package_is "$manager" 'https://example.com/fd' refused
  done
}

@test "conf file: writing what the reader would refuse changes nothing" {
  local file_text='[[settings]]
shell = zsh'
  printf '%s\n' "$file_text" >"$CONF_FILE"
  # Checks one refused value. Arguments: the section, the key and the value.
  assert_value_refused() {
    run --separate-stderr run_reader set_conf_value "$CONF_FILE" "$@"
    assert_exit_code 1
    assert_contains "$stderr" "can't write"
    assert_file_text "$CONF_FILE" "$file_text"
  }
  assert_value_refused settings colour red
  assert_value_refused settings check_for_updates maybe
  assert_value_refused setting shell zsh
  assert_value_refused fd.links folder "~/fd"
  assert_value_refused hooks bash off
  assert_value_refused fd.tool gui false
  assert_value_refused tools bat yes
  run --separate-stderr run_reader set_conf_names "$CONF_FILE" settings bat
  assert_exit_code 1
  assert_file_text "$CONF_FILE" "$file_text"
  run_reader set_conf_value "$CONF_FILE" settings check_for_updates false
  assert_contains "$(cat "$CONF_FILE")" "check_for_updates = false"
}
