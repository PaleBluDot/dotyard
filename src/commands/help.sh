# The help, for -h and --help: dotyard --help, and dotyard <command> --help.
#
# This has the overview. The texts for each command are in help-texts.sh.

# Shows the help. Every command has a function show_help_for_<name>, with _ for
# every - in the name.
#   $1: a command, or nothing for the overview
# Exit code: 2 for a command that doesn't exist.
show_help() {
  local command_name="$1"
  if [[ -z $command_name ]]; then
    show_help_overview
  else
    check_command_exists "$command_name"
    "show_help_for_${command_name//-/_}"
  fi
}

# Shows all commands, grouped by purpose, and all flags.
show_help_overview() {
  cat <<'EOF'
Install, link and manage the tools in your dotfiles repo.

Usage: dotyard [command] [arguments] [flags]
EOF
  show_command_groups
  echo
  show_flags
  cat <<'EOF'

Flags can be anywhere on the line. Short ones combine: -dv

  dotyard <command> --help  explains one command
  dotyard info              shows where every file is
EOF
}

# Shows a heading for each group, with one line for each of its commands.
show_command_groups() {
  local group name arguments choices flags summary shown_group=""
  while IFS='|' read -r group name arguments choices flags summary; do
    if [[ $group != "$shown_group" ]]; then
      printf '\n%s:\n' "$group"
      shown_group="$group"
    fi
    printf '  %-23s  %s\n' "$name${arguments:+ $arguments}" "$summary"
  done < <(print_command_table)
}

# Shows one line for each flag.
show_flags() {
  local short_flag long_flag summary
  echo "Flags:"
  while IFS='|' read -r short_flag long_flag summary; do
    # Without a short form, spaces keep the long forms below each other.
    printf '  %-4s%-19s  %s\n' "${short_flag:+$short_flag, }" "$long_flag" "$summary"
  done < <(print_flag_table)
}
