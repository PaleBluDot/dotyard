# Writes dotyard.conf, the file that says what this machine uses.
#
# Only the lines that have to change are changed: comments, the other settings
# and the user's own edits stay. Other files change dotyard.conf only through the
# functions here. set_conf_value and set_conf_names in read-conf-file.sh do the
# writing. They don't know about --dry-run, so it is checked here before them.

# true once this run has made dotyard.conf. What isn't in it then wasn't taken out by the
# user, see config_lists_fonts in packages/install-fonts.sh.
CONFIG_IS_NEW=false

# Prints a new dotyard.conf. All three arguments are optional, and every line in
# them ends in a newline.
#   $1: lines for [[settings]], such as "shell = zsh"
#   $2: the tools for [[required]], one per line
#   $3: the tools for [[tools]], one per line
# Exit code: 1 when printing fails, for example on a full disk.
print_new_config() {
  local settings_lines="${1:-}" required_tools="${2:-}" other_tools="${3:-}"
  # Every step needs its own || return 1: create_config_file calls this in an
  # "if", and Bash doesn't stop at a failed command there.
  cat <<EOF || return 1
# What this machine uses. Keep this file out of your dotfiles repo.
# dotyard changes only the names in [[required]] and [[tools]], the shell, fonts and
# password manager you pick on the setup screen, the repo, what you change with dotyard
# config set, and the sections that dotyard add needs for a tool. The rest is yours.
# docs/manifest.md in dotyard's repo explains the format.

[[settings]]
${settings_lines}# Take the # off a line to use it.
#
# The folder of your dotfiles repo. dotyard init fills it in.
# repo = ~/dotfiles
#
# This machine's login shell: zsh, bash or fish.
# shell = zsh
#
# log_file = ~/.local/state/dotyard/dotyard.log
# backup_suffix = .bak
#
# Without this, dotyard says when there is a new version.
# check_for_updates = false
#
# Where the secrets in your config files come from: 1password or none. dotyard setup
# only asks for it when a config of a tool you pick has secrets to fill in.
# password_manager = 1password
# Stay signed in to it until shutdown, instead of only for one run.
# keep_password_session = true

[[packages]]
# Packages without a config, which "dotyard link" installs too. One line for each
# package manager, with spaces between the packages:
# apt = htop jq

[[fonts]]
# Fonts with icons, by their Nerd Fonts names. You can pick them in dotyard setup:
# nerd = FiraCode JetBrainsMono

[[repos]]
# Your own git repos, and where to clone them:
# owner/repo = ~/code/repo

[[required]]
# One tool on each line. Only "dotyard unlink --force" removes these.
EOF
  # LC_ALL=C: the same order as set_conf_names uses.
  printf '%s' "$required_tools" | LC_ALL=C sort -u || return 1
  cat <<EOF || return 1

[[tools]]
# The other tools used here, one on each line. dotyard adds a tool that gets
# installed, unless you switched it off, and takes off one that was removed. One you
# add yourself stays until "dotyard link" installs it. A tool with a hook only goes in
# when you pick it, as in: dotyard link git
EOF
  printf '%s' "$other_tools" | LC_ALL=C sort -u || return 1
}

# Checks that the folder of dotyard.conf isn't a link into the dotfiles repo. The old
# dotfiles script had its config there. This file must never end up in git.
# Exit code: 1 when it is, after saying so.
check_config_folder_is_outside_repo() {
  if config_folder_links_into_repo; then
    log error "$(shorten_home_path "$CONFIG_DIR") still links into the repo; dotyard.conf must not go in git (run: dotyard doctor)"
    return 1
  fi
}

# Makes dotyard.conf when there is none yet. The fonts that dotyard installed before go in
# it, as the installed tools do. Otherwise a next run would remove them.
#   $1, $2, $3: what goes in it, see print_new_config (optional)
# Exit code: 1 when the file can't be there, after saying why.
create_config_file() {
  local shown_config_file remembered_fonts new_config_file="$DOTYARD_CONFIG.new.$$"
  shown_config_file="$(shorten_home_path "$DOTYARD_CONFIG")"
  check_config_folder_is_outside_repo || return 1
  if [[ -f $DOTYARD_CONFIG ]]; then
    return 0
  fi
  if [[ -e $DOTYARD_CONFIG || -L $DOTYARD_CONFIG ]]; then
    log error "$shown_config_file isn't a file, or links to one that is gone; move it away first"
    return 1
  fi
  # Nothing has read this yet when the dotfiles repo isn't there.
  load_remembered_packages
  remembered_fonts="$(join_remembered_fonts)"
  # Under another name first: a half-written dotyard.conf would count as the real
  # one, and what is imported would be lost.
  # The umask makes a new folder and the file ones that only the user can write to.
  # Otherwise check-hook-file.sh refuses the hooks in the folder, and somebody else could
  # name another dotfiles repo in the file. In a subshell, so that it counts only here.
  if ! (umask go-w && mkdir -p "$CONFIG_DIR" && print_new_config "$@" >"$new_config_file") ||
    { [[ -n $remembered_fonts ]] && ! set_conf_value "$new_config_file" fonts nerd "$remembered_fonts"; }; then
    rm -f "$new_config_file"
    log error "couldn't write $shown_config_file"
    return 1
  fi
  # Another run can have made the file since the check above. That one stays.
  if [[ -f $DOTYARD_CONFIG ]]; then
    rm -f "$new_config_file"
    return 0
  fi
  if ! mv "$new_config_file" "$DOTYARD_CONFIG"; then
    rm -f "$new_config_file"
    log error "couldn't write $shown_config_file"
    return 1
  fi
  CONFIG_IS_NEW=true
  if [[ -n $remembered_fonts ]]; then
    log info "dotyard.conf: added the fonts that dotyard installed: $remembered_fonts"
  fi
}

# Writes both lists of tools into dotyard.conf, each in alphabetical order. Not for
# a dry run: the caller checks that.
#   $1: the tools for [[required]], one per line
#   $2: the tools for [[tools]], one per line
# Exit code: 1 when they couldn't be written.
write_config_tool_lists() {
  create_config_file || return 1
  if ! set_conf_names "$DOTYARD_CONFIG" required "$1" || ! set_conf_names "$DOTYARD_CONFIG" tools "$2"; then
    log error "couldn't update the tools in $(shorten_home_path "$DOTYARD_CONFIG")"
    return 1
  fi
}

# Prints a list without one of its lines. Every line ends in a newline.
#   $1: the text to leave out
#   $2: the list, one per line
print_list_without() {
  local line
  while IFS= read -r line; do
    if [[ -n $line && $line != "$1" ]]; then
      printf '%s\n' "$line"
    fi
  done <<<"$2"
}

# Puts a tool in one of the lists of dotyard.conf and takes it off the other one.
# Also remembers whether the user switched it off, see follow-installed-tools.sh.
#   $1: the tool
#   $2: required, tools, or none to take it off both
# Exit code: 1 when dotyard.conf has a mistake in it or couldn't be written, after
# saying why.
move_tool_to_config_list() {
  local tool="$1" new_list="$2" old_list required_tools other_tools change
  load_machine_config
  # Both lists are written as a whole. A line that the user added during this run
  # would be lost without reading the file again. Not in a dry run: that one
  # remembers changes that aren't in the file.
  if [[ $DRY_RUN != true ]] && ! read_machine_config_again; then
    log error "$tool: not saved in dotyard.conf"
    return 1
  fi
  if [[ $new_list == none ]]; then
    remember_switched_off_tool "$tool" true
  else
    remember_switched_off_tool "$tool" false
  fi
  old_list="$(print_config_list_of_tool "$tool")"
  if [[ $old_list == "$new_list" || ($new_list == none && $old_list == -) ]]; then
    log debug "$tool: dotyard.conf already has it as $old_list"
    return 0
  fi

  required_tools="$(print_list_without "$tool" "$REQUIRED_TOOL_NAMES")"$'\n'
  other_tools="$(print_list_without "$tool" "$OTHER_TOOL_NAMES")"$'\n'
  case "$new_list" in
    required)
      required_tools+="$tool"$'\n'
      change="added to [[required]]"
      ;;
    tools)
      other_tools+="$tool"$'\n'
      change="added to [[tools]]"
      ;;
    none) change="taken off [[$old_list]]" ;;
  esac

  if [[ $DRY_RUN == true ]]; then
    log info "dry run, $tool: would be $change in dotyard.conf"
  else
    write_config_tool_lists "$required_tools" "$other_tools" || return 1
    log info "$tool: $change in dotyard.conf"
  fi
  # A dry run remembers it too, so that what follows is shown as it would be.
  REQUIRED_TOOL_NAMES="$required_tools"
  OTHER_TOOL_NAMES="$other_tools"
}

# Saves one setting in dotyard.conf. It replaces the setting's own line. Without
# one, it becomes the first line under [[settings]].
#   $1: the name
#   $2: the value
# Exit code: 1 when dotyard.conf couldn't be written.
save_setting() {
  local name="$1" value="$2"
  if [[ $(print_setting "$name") == "$value" ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would set $name = $value in dotyard.conf"
    keep_setting "$name" "$value"
    return 0
  fi
  create_config_file || return 1
  if ! set_conf_value "$DOTYARD_CONFIG" settings "$name" "$value"; then
    log error "couldn't set $name in $(shorten_home_path "$DOTYARD_CONFIG")"
    return 1
  fi
  log info "$name = $value in dotyard.conf"
  keep_setting "$name" "$value"
}
