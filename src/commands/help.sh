# The help command: dotyard help [command].
#
# Holds the overview and the help text of every command.

cmd_help() {
  local topic="${1:-}"
  case "$topic" in
    "") show_help_overview ;;
    add)
      cat <<'EOF'
dotyard add <tool...> [-d] [-v] [--force]

Adopt an existing tool config from ~/.config/<tool> into the dotfiles repo:
  1. Copies ~/.config/<tool> into config/<tool> in the repo.
  2. Detects the package that installed the tool on this machine.
  3. Adds an entry into config/dotfiles/manifest.yml with the package
     and links mapping.
  4. Backs up ~/.config/<tool> to <tool>.bak (or deletes with --force).
  5. Links the tool into place and registers it in config.yml (tools:).

  -d  show what would happen, change nothing
  -v  show every step
  --force  overwrite existing repo config or manifest.yml entry

Example:
  dotyard add starship
  dotyard add -dv nvim
EOF
      ;;
    remove)
      cat <<'EOF'
dotyard remove <tool...> [-d] [-v] [--force]

Reverse dotyard add without removing the installed package:
  1. Removes the repo symlink at ~/.config/<tool>.
  2. Restores ~/.config/<tool>.bak when it exists.
  3. Removes the tool from config.yml and manifest.yml.
  4. Removes config/<tool> from the repo.

The live config must still be a link into this repo. Without --force, a
missing backup stops the removal so the old config is not lost.

  -d  show what would happen, change nothing
  -v  show every step
  --force  remove the link and repo copy even when no .bak exists

Example:
  dotyard remove foot
EOF
      ;;
    link)
      cat <<'EOF'
dotyard link [tool...] [--required] [-d] [-v] [--force]

Install tools and link their configs: install the package if it's missing
(neither its command nor the package manager finds it), link every config,
clone its repos, run its hook, and add it to config.yml (tools:).
No tool = every tool in config.yml. --required adds the named tools to
required: instead (unlink and the interactive screen keep those).

Order: priority: high first, then the required tools, then the rest.
A tool with nothing to install here (~ in manifest.yml, or no package:) is
still linked, and dotyard checks that its command is there. A tool that
isn't used on this platform is skipped. Repos under clone: are cloned once
the links are in place, only when missing (an existing clone is never
touched). Then config/dotfiles/hooks/<tool>.sh runs, if there is one.

A tool that used to link its whole folder and now links files inside it:
the old folder link becomes a real folder, and clones that were made
through it (so really inside the repo, gitignored) are moved out of the
repo into it instead of being cloned again.

What's in the way of a link:
  nothing                   link it
  already our link          "already linked"
  a real file               ask, back it up to <file>.bak, link it
  a real folder             leave it alone (warn)
  a link to somewhere else  ask, replace it

Never touches anything inside the repo (through a linked folder), apart
from moving gitignored clones out of it as above.

System files (a dest outside $HOME, e.g. omarchy, limine) get a
root-owned copy instead of a symlink. When one is missing or differs from
the repo, linking asks for your sudo password first; refused = nothing
changes. All in place = no password. A copy that differs from the repo is
replaced after you say y (the old one is kept in /var/lib/dotyard/backup).

A file with op:// references (e.g. ~/.ssh/config) is filled in from
1Password, only again when its source in the repo changed; --force fills
it in again anyway (for values changed in 1Password).

With no tool named, shell: in config.yml (zsh, bash or fish) is linked
and required, and made the login shell with chsh when it isn't yet.

Things to do by hand (apps to download) are listed under "Next steps" at
the end.

  -d  show what would happen, change nothing (doesn't ask for sudo)
  -v  also show the package manager's output and ls -l of each link
  --force  no questions, no backups: replace files and folders, and fill
           in 1Password files again
  --required  add the named tools to required: in config.yml

Examples:
  dotyard link -dv nvim fd
  dotyard link --required git
EOF
      ;;
    unlink)
      cat <<'EOF'
dotyard unlink [tool...] [-d] [-v] [--force]

Remove tools: the package, then its clones (only real clones of the repo
manifest.yml names), then the config links (backups are put back), then
the tool comes off config.yml. Doesn't ask before removing the package.
Hook steps aren't undone.

  dotyard unlink             interactive: pick from the tools in config.yml
  dotyard unlink cowsay      that tool

Removes the package only (pacman -R, apt remove, ...), never its
dependencies. If removing fails, the tool stays linked and in config.yml.
A tool with nothing to install here is just unlinked.

A required tool (required: in config.yml) isn't removed; --force removes
it and takes it off required:.

  -d  show what would happen, change nothing
  -v  show every step
  --force  also remove required tools

Example:
  dotyard unlink -dv cowsay
EOF
      ;;
    interactive)
      cat <<'EOF'
dotyard [-d] [-v] [--force]

Interactive setup, four steps:
  1. every tool used on this platform, the ones in config.yml switched on.
     Switched on = link (install + link), switched off = unlink (unlink +
     remove the package). Required tools can't be switched off here.
  2. which of the picked tools are required on this machine.
  3. the theme (config/omarchy/themes; theme-set switches to it after the
     tools are set up; keeping the current one changes nothing).
  4. the login shell: zsh, bash or fish, starting on the current one. Asked
     once: saved as shell: in config.yml, linked, required here, and set
     with chsh (asks for your password). --force asks again. Not on
     Windows.

With gum (installed first, priority: high): checkbox lists, with gum's
keys shown under each list (x toggles, Enter = done); Esc = cancel
(nothing changes).
Without gum: numbered lists, [x] = on, [R] = required; type numbers to
switch (1 3 5, 2-4, a = all), Enter = continue.

  -d  show what would happen, change nothing
  -v  show every step (quiet otherwise; everything goes to the log)
  --force  no questions, no backups: replace whatever is in the way
EOF
      ;;
    wipe)
      cat <<'EOF'
dotyard wipe [-d] [-v]

Undo everything dotyard set up on this machine, to test it again from
scratch:
  - every tool used here: remove its clones, its links and system copies
    (backups are put back), and for the tools in config.yml its package
    (not the required ones)
  - then dotyard's own link (~/.local/bin/dotyard)

Kept: required packages, config.yml (so "dotyard link" sets up the
same tools again), and everything the repo tracks: no tracked file is
changed or removed (a gitignored clone inside it is removed with its
tool). The log stays too. Hook steps aren't undone. A package others
depend on (e.g. Omarchy's) can't be removed: wipe reports it and carries
on.

Shows the list first, then asks you to type the hostname. Asks for sudo
when a tool has system files.

  -d  show the list and what would run, change nothing
  -v  show every step

Example:
  dotyard wipe -d
EOF
      ;;
    update)
      cat <<'EOF'
dotyard update [-d] [-v] [--force]

Brings this machine up to date with the latest changes in the dotfiles
repo. When the update brings a new release, it ends with the
version change and what's new in it.

  -d       show what's coming in and change nothing
  -v       show every step, including each hook as it runs
  --force  run the hooks with --force

Examples:
  dotyard update
  dotyard update -d
EOF
      ;;
    status)
      cat <<'EOF'
dotyard status [tool] [-v]

  dotyard status          every tool used here: CONFIG (required, tools
                           or - for not in config.yml), INSTALLED, LINKED
  dotyard status nvim   one tool: package, command, where it's installed,
                           version, its hook, and each link (source,
                           symlink, problem)

Changes nothing.

Example:
  dotyard status nvim
EOF
      ;;
    doctor)
      cat <<'EOF'
dotyard doctor [tool] [-d] [-v]

Check that everything dotyard needs is in place, and fix what it can:
  OS and package manager, git, yq (installs either when missing; on
  Debian/Ubuntu yq comes from its GitHub release, checksum-verified),
  manifest.yml and config.yml, the dotyard command link, PATH, and every
  tool in manifest.yml (platform names, link sources, hooks).

  dotyard doctor          everything above
  dotyard doctor nvim     one tool: OS, yq and manifest.yml (git too when
                           it clones a repo), then its manifest.yml
                           problems, package and command here, its hook,
                           and each link (source there, linked or not)

Exit code 1 when a check fails.

  -d  show what it would install or link, change nothing
  -v  show what every tool resolves to on this machine

Example:
  dotyard doctor -dv
  dotyard doctor nvim
EOF
      ;;
    list)
      cat <<'EOF'
dotyard list aliases|functions|tools

Names only, one per line, so it pipes into fzf or grep:
  aliases     every alias in config/shell/aliases, sorted, each once
              (the ones set only for zsh or only for bash too)
  functions   every function in config/shell/functions/, sorted
  tools       every tool, in manifest.yml order, then the hook-only ones

Changes nothing. aliases and functions work without yq.

Examples:
  dotyard list aliases | fzf
  dotyard list tools | grep -c .
EOF
      ;;
    help)
      cat <<'EOF'
dotyard help [command]

Show the overview, or help for one command:
  link, unlink, interactive, update, wipe, status, doctor, list, help
EOF
      ;;
    *)
      log error "no help for unknown command: $topic (see: dotyard help)"
      exit 2
      ;;
  esac
}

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
  wipe                  undo everything dotyard set up here (for re-testing)
  status [tool]         what's installed and linked
  doctor [tool]         check (and fix) what dotyard needs
  list <type>           names only: aliases, functions or tools
  help [command]        this overview, or help for one command

Flags (work anywhere on the line):
  -d, --dry-run         show what would happen, change nothing
  -v, --verbose         show every step
  --force               no questions, no backups (link, update, interactive);
                        unlink: also required tools
  --required            link: add the tools to required: in config.yml
  --no-color            the banner without colour (interactive, update)
  --version             print "dotyard <version>" and stop: the latest git
                        tag (e.g. v2.1.7); before the clone, the newest tag
                        on GitHub; offline, "unknown"
  Short flags combine: -dv

The interactive setup and update start with a "dotyard" banner on a
terminal at least 84 columns wide, fading through the terminal's ANSI
colours. help, status and doctor start with "dotyard <version>".

Files:
  tools:   ${DOTYARD_TOOLS:-<not found>}
  hooks:   ${HOOKS_DIR:-<not found>}
  config:  ${DOTYARD_CONFIG:-<not found>}  (this machine)
  log:     ${LOG_FILE:-<not available>}

More: dotyard help <command>
EOF
}
