# The help command: dotyard help [command].
#
# This has the overview. The texts for each command are in help-texts.sh.

# Shows the help.
#   $1: a command, or nothing for the overview
# Exit code: 2 for a command that doesn't exist.
cmd_help() {
  local command_name="${1:-}"
  case "$command_name" in
    "") show_help_overview ;;
    add) show_help_for_add ;;
    remove) show_help_for_remove ;;
    link) show_help_for_link ;;
    unlink) show_help_for_unlink ;;
    interactive) show_help_for_interactive ;;
    wipe) show_help_for_wipe ;;
    update) show_help_for_update ;;
    self-update) show_help_for_self_update ;;
    status) show_help_for_status ;;
    doctor) show_help_for_doctor ;;
    backup) show_help_for_backup ;;
    restore) show_help_for_restore ;;
    list) show_help_for_list ;;
    help) show_help_for_help ;;
    *)
      log error "no help for unknown command: $command_name (see: dotyard help)"
      exit 2
      ;;
  esac
}

# Shows all commands and flags, and where the files of this machine are.
show_help_overview() {
  cat <<EOF
Install, link and manage the tools in this repo.

Usage: dotyard [command] [tool...] [flags]
       dotyard                  interactive setup (help interactive)

Commands:
  add <tool...>         adopt a ~/.config/<tool> folder into the repo
  remove <tool...>      undo add, restore the old config, and remove the repo copy
  link [tool...]        install tools and link their configs (no tool = config.yml)
  unlink [tool...]      remove tools and their links (no tool = pick from a list)
  update                pull the repo, run the hooks, show what changed
  self-update           update dotyard itself (--check: only look)
  wipe                  undo everything dotyard set up here (for re-testing)
  status [tool]         what's installed and linked
  doctor [tool]         check (and fix) what dotyard needs
  backup <folder>       copy the files listed in backup.yml to a folder
  restore <folder>      put the files of a backup back
  list <type>           names only: aliases, functions or tools
  help [command]        this overview, or help for one command

Flags (work anywhere on the line):
  -d, --dry-run         show what would happen, change nothing
  -v, --verbose         show every step
  --force               no questions, no backups (link, update, interactive);
                        unlink, remove: also required tools
  --required            link: add the tools to required: in config.yml
  --no-color            the banner without colour (interactive, update)
  --version             print "dotyard <version>" and stop; in a clone of
                        dotyard's repo, the version git describes
  --check               self-update: only say whether there is a newer version
  Short flags combine: -dv

The interactive setup and update start with a "dotyard" banner on a
terminal at least 84 columns wide, fading through the terminal's ANSI
colours. help, status and doctor start with "dotyard <version>".

Files:
  tools:   ${DOTYARD_TOOLS:-<not found>}
  changes: ${DOTYARD_CONF_FILE:-<not found>}  (yours, to a tool's package or links)
  hooks:   ${HOOKS_DIR:-<not found>}
  config:  ${DOTYARD_CONFIG:-<not found>}  (this machine)
  log:     ${LOG_FILE:-<not available>}
  journal: journalctl -t dotyard   (Linux with systemd: each run's start,
           end, changes, warnings and errors)

More: dotyard help <command>
EOF
}
