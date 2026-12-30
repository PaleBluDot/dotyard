# The one list of dotyard's commands, flags and environment variables.
#
# The help, the completions, the man page, dotyard info and the check whether a
# command exists all read these tables. Two things are somewhere else:
#   the text of dotyard <command> --help   in commands/help-texts.sh
#   setting a variable for each flag       in read_command_line, in
#                                          core/command-line.sh

# Prints one line per command, in the order help shows them, with | between:
#   group       commands with the same group are shown together, so keep the
#               lines of a group next to each other
#   name        the function that runs it is cmd_<name>, with _ for every -
#   arguments   as help shows them
#   choices     what completions offer for the arguments:
#                 none             nothing
#                 tools            the names of the tools
#                 config-folders   the folders in ~/.config
#                 folders          any folder
#                 other words      exactly those words
#   flags       the flags that do something for it, apart from the ones that
#               work for every command
#   summary     what it does, in one line
print_command_table() {
  cat <<'EOF'
Getting started|init|[address]|none|--dry-run --path|get your dotfiles repo, then start setup
Getting started|setup||none|--dry-run --force --no-color|choose your tools and login shell (or just: dotyard)
Getting started|config|<action>|get set print path|--dry-run|show or change your settings
Getting started|ssh|[action]|keys register allow|--dry-run --ip --tailscale --user --port --change|set up SSH: a key, your other computers, who may sign in
Tools|link|[tool...]|tools|--dry-run --force --required|install tools and link their configs
Tools|unlink|[tool...]|tools|--dry-run --force|remove tools and their links
Tools|add|<tool...>|config-folders|--dry-run --force|move a config from ~/.config into your dotfiles repo
Tools|remove|<tool...>|tools|--dry-run --force|undo add: put the old config back
Tools|archive|<tool...>|tools|--dry-run --force|put away tools you no longer use
Tools|list|<type>|aliases functions tools||print only names: aliases, functions or tools
Tools|status|[tool]|tools||show what is installed and linked
Maintenance|update||none|--dry-run --force --no-color|get the latest dotfiles and show what changed
Maintenance|self-update||none|--dry-run --check|update dotyard itself
Maintenance|doctor|[tool]|tools|--dry-run|check what dotyard needs, and fix what it can
Maintenance|backup|<folder>|folders|--dry-run --force|copy the files listed in backup.conf to a folder
Maintenance|restore|<folder>|folders|--dry-run|put the files of a backup back
Maintenance|wipe||none|--dry-run|undo everything dotyard set up on this machine
About dotyard|info||none||show the version, the platform and where files are
About dotyard|gen-completions|<shell>|bash zsh fish||print the completions for bash, zsh or fish
EOF
}

# Prints one line per flag, with | between: the short form (can be empty), the
# long form, and what it does. read_command_line has to know the same flags.
print_flag_table() {
  cat <<'EOF'
-d|--dry-run|show what would happen, change nothing
|--force|no questions, no backups; unlink: also required tools
|--required|link: also mark the tools as required
|--no-color|show the banner without colour
|--path|init: the folder for your dotfiles repo
|--check|self-update: only say whether there is a newer version
|--ip|ssh register: the address of this computer
|--tailscale|ssh register: use its Tailscale address
|--user|ssh register: the user to sign in as
|--port|ssh register: the port, normally 22
|--change|ssh allow: choose again which keys may sign in
-v|--verbose|show every step
-h|--help|explain dotyard, or the command on the same line
-V|--version|print the version; self-update: the version to install
EOF
}

# Prints one line per environment variable that dotyard reads, with | between:
# the name and what it is for.
print_environment_table() {
  cat <<'EOF'
DOTYARD_REPO|the folder of your dotfiles repo
EOF
}

# Prints the names of all commands, one per line.
list_commands() {
  local group name other_fields
  while IFS='|' read -r group name other_fields; do
    echo "$name"
  done < <(print_command_table)
}

# Says whether there is a command with this name.
#   $1: the name
command_exists() {
  local name
  while IFS= read -r name; do
    if [[ $name == "$1" ]]; then
      return 0
    fi
  done < <(list_commands)
  return 1
}

# Says whether a flag does something for a command. Only for flags that don't
# work for every command.
#   $1: the command
#   $2: the long form of the flag, such as --force
command_has_flag() {
  local group name arguments choices flags summary
  while IFS='|' read -r group name arguments choices flags summary; do
    # The spaces make sure that only a whole flag matches.
    if [[ $name == "$1" && " $flags " == *" $2 "* ]]; then
      return 0
    fi
  done < <(print_command_table)
  return 1
}
