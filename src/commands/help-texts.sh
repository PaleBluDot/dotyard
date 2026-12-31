# The help text of every command, for dotyard <command> --help.
#
# One function for each command: show_help_for_<name>, with _ for every - in the
# name. The flags here have to match the ones in core/command-table.sh.

# Shows the help for dotyard add.
show_help_for_add() {
  cat <<'EOF'
dotyard add <tool...> [-d] [-v] [--force]

Adopt an existing tool config from ~/.config/<tool> into the dotfiles repo:
  1. Copies ~/.config/<tool> into config/<tool> in the repo.
  2. Detects the package that installed the tool on this machine.
  3. Writes the package or the link in ~/.config/dotyard/dotyard.conf, only
     when dotyard's own manifest and the defaults don't fit.
  4. Backs up ~/.config/<tool> to <tool>.bak, also with --force. An older
     <tool>.bak is never replaced: add stops before it starts.
  5. Links the tool into place and adds it to [[tools]] in dotyard.conf.

  -d  show what would happen, change nothing
  -v  show every step
  --force  replace an existing config/<tool> in the repo; the older one is
           kept as ~/.config/<tool>.repo.bak

Example:
  dotyard add starship
  dotyard add -dv nvim
EOF
}

# Shows the help for dotyard remove.
show_help_for_remove() {
  cat <<'EOF'
dotyard remove <tool...> [-d] [-v] [--force]

Reverse dotyard add without removing the installed package:
  1. Removes the repo symlink at ~/.config/<tool>.
  2. Restores ~/.config/<tool>.bak when it exists.
  3. Removes the tool from dotyard.conf, and the link that add wrote there.
     A package section stays: it can be your own.
  4. Removes config/<tool> from the repo.

The live config must still be a link into this repo. Without --force, a
missing backup stops the removal so the old config is not lost, and a
required tool ([[required]] in dotyard.conf) is kept.

  -d  show what would happen, change nothing
  -v  show every step
  --force  remove the link and repo copy even when no .bak exists, and
           also a required tool

Example:
  dotyard remove foot
EOF
}

# Shows the help for dotyard archive.
show_help_for_archive() {
  cat <<'EOF'
dotyard archive <tool...> [-d] [-v] [--force]

Put away tools you no longer use. For each tool, after asking once:
  1. Removes its links, and puts backups back, as dotyard unlink does.
  2. Moves config/<tool> to archive/<tool> in your dotfiles repo.
  3. Takes it off [[required]] and [[tools]] in dotyard.conf.

Deletes no config, and never replaces something in archive/. The package and
the clones stay on this machine. Nothing is committed.

Only moves plain files that git keeps as they are. When the folder has files
that git ignores, files with a git filter (such as git-crypt), a submodule, or
is a link, it names them and changes nothing: move or remove those first.

An archived tool is no longer a tool for any dotyard command. To bring it
back, move its folder from archive/ to config/ and run dotyard link <tool>.
On your other machines, dotyard update does steps 1 and 3 before it pulls. If
you used git pull yourself there, run dotyard unlink <tool> after it.

  -d  show what would happen, change nothing
  -v  show every step
  --force  don't ask, and also archive a required tool

Example:
  dotyard archive foot
EOF
}

# Shows the help for dotyard link.
show_help_for_link() {
  cat <<'EOF'
dotyard link [tool...] [--required] [-d] [-v] [--force]

Install tools and link their configs: install the package if it's missing
(neither its command nor the package manager finds it), link every config,
clone its repos, run its hook, and add it to [[tools]] in dotyard.conf.
No tool = every tool in dotyard.conf. --required adds the named tools to
[[required]] instead (unlink and the setup screen keep those).

Order: priority: high first, then the required tools, then the rest.
A tool is a folder or file in the repo's config/. Its package and links come
from ~/.config/dotyard/dotyard.conf, then dotyard's own manifests, then the
defaults: a package with the tool's name, and config/<tool> linked to
~/.config/<tool>. The first package manager that has the tool and works here
is used: the system's own, yay or paru, mise, cargo, npm.
A tool with nothing to install here (a package of -) is still linked, and
dotyard checks that its command is there. A tool that isn't used on this
platform is skipped. Repos under [[clone]] are cloned once the links are in
place, only when missing (an existing clone is never touched). Then your own
hook for the tool runs, if there is one in ~/.config/dotyard/hooks/.

A tool that used to link its whole folder and now links files inside it:
the old folder link becomes a real folder, and clones that were made
through it (so really inside the repo, gitignored) are moved out of the
repo into it instead of being cloned again.

What's in the way of a link:
  nothing                   link it
  already our link          "already linked"
  a real file               ask, back it up to <file>.bak, link it
  a real folder             the same, also with --force: never deleted
  a link to somewhere else  ask, replace it

Never touches anything inside the repo (through a linked folder), apart
from moving gitignored clones out of it as above.

System files (a dest outside $HOME, e.g. omarchy, limine) get a
root-owned copy instead of a symlink. When one is missing or differs from
the repo, linking asks for your sudo password first; refused = nothing
changes. All in place = no password. A copy that differs from the repo is
replaced after you say y. The file from before dotyard is kept in
/var/lib/dotyard/backup, also with --force. A copy that you edited is kept
next to it, with .edited-1 after its name.

A file with secret:// or op:// references (e.g. ~/.ssh/config) is filled in
from your password manager, only again when its source in the repo changed;
--force fills it in again anyway (for values that changed there). New
secrets are listed first, and dotyard asks once. --force lists them without
asking. A file of your own in its place is backed up first, after asking.
With --force there is no question and no backup.

With no tool named, the shell in dotyard.conf (zsh, bash or fish) is linked
and required, and made the login shell with chsh when it isn't yet. After the
tools, the missing packages in [[packages]] of dotyard.conf are installed: the ones
without a config. unlink and wipe leave those alone.
Also installs the missing fonts in [[fonts]], and clones the repos in [[repos]]
that aren't there yet. When one fails, the rest goes on and the exit code is 1.
A font is only removed when dotyard installed it and you took its name off
[[fonts]]. Without a [[fonts]] section, no font is removed.

Things to do by hand (apps to download) are listed under "Next steps" at
the end.

  -d  show what would happen, change nothing (doesn't ask for sudo)
  -v  also show the package manager's output and ls -l of each link
  --force  no questions, no backups of files: replace what is in the way,
           and fill in files with secrets again
  --required  add the named tools to [[required]] in dotyard.conf

Examples:
  dotyard link -dv nvim fd
  dotyard link --required git
EOF
}

# Shows the help for dotyard unlink.
show_help_for_unlink() {
  cat <<'EOF'
dotyard unlink [tool...] [-d] [-v] [--force]

Remove tools: the clones (only real clones of the repo that [[clone]] names, and
not one with something of yours in it), then the config links (backups are put
back), then the package, then the tool comes off dotyard.conf. With a tool
named, it doesn't ask before removing the package. Hook steps aren't undone.

Only removes a package that dotyard installed, with the package manager that
installed it. One that was there before, or that dotyard installed before it
remembered them, stays.

  dotyard unlink             pick from the tools in dotyard.conf, and say yes
                             once for all of them
  dotyard unlink cowsay      that tool

Removes the package only (pacman -R, apt remove, ...), never its
dependencies. A package that another package needs stays, and unlink says which
one. If a link or system file can't be removed, the package stays too. The tool
then stays in dotyard.conf, also when removing the package fails.
A backup (.bak) goes back when dotyard removes its own link. When that link is
gone already, the .bak can be your own: it stays, and unlink names it.
A tool with nothing to install here is just unlinked. An archived tool can be
unlinked too: its package and the links that are left go.

A required tool ([[required]] in dotyard.conf) isn't removed; --force removes
it and takes it off [[required]].

  -d  show what would happen, change nothing
  -v  show every step
  --force  also remove required tools

Example:
  dotyard unlink -dv cowsay
EOF
}

# Shows the help for dotyard init.
show_help_for_init() {
  cat <<'EOF'
dotyard init [address] [--path <folder>] [-d]

Get your dotfiles repo on this machine, and go straight on to dotyard setup, where
you choose your tools. dotyard remembers where the repo is.

  dotyard init owner/repo       clone it from GitHub, unless it is there already
  dotyard init <git address>    the same, from any git server
  dotyard init --path <folder>  use a repo that is already in that folder
  dotyard init                  ask which repo to clone and where to put it. With only
                                Enter it makes a new one: a config/ folder and a first
                                commit. Setup then offers every tool dotyard knows

Leaving setup keeps the repo; dotyard setup goes on later. Without a terminal, and
with -d, init doesn't start setup.

Without an address, init asks where to put the repo. With one it goes in ~/dotfiles, or
in the folder after --path. A folder with something
in it is never changed, and nothing is pushed or made on GitHub.
Use --path only for a repo that you made or cloned yourself: the git settings
in a folder from somebody else can run programs.

A private repo works through your own login: gh for owner/repo when you are
logged in to it, otherwise git, with SSH or a saved password.

  -d  show what would happen, change nothing

Examples:
  dotyard init octocat/dotfiles
  dotyard init git@github.com:octocat/dotfiles.git --path ~/code/dotfiles
EOF
}

# Shows the help for dotyard config.
show_help_for_config() {
  cat <<'EOF'
dotyard config get <key>
dotyard config set <key> <value> [-d]
dotyard config print
dotyard config path

Show or change the settings of this machine, in ~/.config/dotyard/dotyard.conf.

  get     print one setting. Exit code 1 when it isn't set
  set     save one setting. Your comments and other lines stay as they are
  print   print all settings
  path    print where the file is

Settings:
  repo               the folder of your dotfiles repo
  shell              your login shell: zsh, bash or fish. This only saves it:
                     dotyard setup also changes the login shell
  log_file           the full path of the log
  backup_suffix      the ending of backups, normally .bak
  check_for_updates  true or false: say when there is a new dotyard
  password_manager   where secrets in config files come from: 1password or none.
                     dotyard setup only asks for it when a config of a picked
                     tool has secrets to fill in, and this isn't set yet
  keep_password_session  true: stay signed in to it until shutdown. Normally false

Tools aren't settings: change those with dotyard link and dotyard unlink. The
lists of fonts and of your own repos, [[fonts]] and [[repos]], are in the same
file. Change those there, or pick the fonts in dotyard setup.

  -d  show what would happen, change nothing

Examples:
  dotyard config set shell zsh
  dotyard config get repo
EOF
}

# Shows the help for dotyard setup.
show_help_for_setup() {
  cat <<'EOF'
dotyard setup [-d] [-v] [--force] [--no-color]

Choose what this machine gets. "dotyard" alone does the same. Without a
dotfiles repo it says how to get one: see dotyard init --help.

The setup screen has these steps:
  1. every tool used on this platform, the ones in dotyard.conf switched on.
     Switched on = link (install + link), switched off = unlink (unlink +
     remove the package, if dotyard installed it). Required tools can't be
     switched off here. A tool that you switch off stays off until you pick it
     again, also when its program is still installed.
  2. which of the picked tools are required on this machine.
  3. the login shell: zsh, bash or fish, starting on the current one. Another
     one is linked, required here, set with chsh, and then saved as shell in
     dotyard.conf. Not on Windows.
  4. the fonts with icons, on a computer with a desktop. A font that you switch
     off is removed only when dotyard installed it.
  5. your password manager, only when a config of a picked tool has secrets to
     fill in and password_manager isn't set yet. Change it with:
     dotyard config set password_manager <name>
Setup also clones the repos in [[repos]] of dotyard.conf that aren't there yet.

Then it shows what will be installed, linked and removed, and which of your own
files are in the way, and asks once whether to go on, also with --force. Until you
say yes no tool changes, and Ctrl-C leaves. There is no way back to an earlier
step: leave, and start again. After the yes, Ctrl-C stops the work, and says what
was finished and what to pick again. When something needs sudo, it asks for your password once, before the
work. chsh asks for it again.

The yes covers your own files too: a file or folder in the way is moved to
<name>.bak. When there is an old .bak, both stay and the tool isn't linked.

With gum installed: checkbox lists, with the keys above each list. Type to filter,
Tab switches a tool on or off, Enter = done. Press Tab before Enter: Enter alone
doesn't switch on the tool that you typed. A gum before 0.15 can't filter, and has
x instead of Tab. When gum is missing and your package manager has it, setup asks
once whether to install it.
Without gum: numbered lists, [x] = on, [R] = required; type numbers to
switch (1 3 5, 2-4, a = all), Enter = continue, q = leave.

  -d  show what would happen, change nothing
  -v  show every step (quiet otherwise; everything goes to the log)
  --force  delete files that are in the way instead of backing them up. The
           summary names them first. Folders still go to .bak
  --no-color  show the banner without colour
EOF
}

# Shows the help for dotyard wipe.
show_help_for_wipe() {
  cat <<'EOF'
dotyard wipe [-d] [-v]

Undo everything dotyard set up on this machine, to test it again from
scratch:
  - every package that dotyard installed for a tool, also when that tool is
    archived or gone from your repo (not for the required ones)
  - every tool used here, and what is left of archived ones: remove its
    clones, its links and system copies (backups are put back; a .bak whose
    link is gone already stays, and wipe names it)
  - the fonts that dotyard installed
  - then dotyard's own link (~/.local/bin/dotyard)

Kept: required packages, dotyard.conf (so "dotyard link" sets up the
same tools again), and everything the repo tracks: no tracked file is
changed or removed (a gitignored clone inside it is removed with its
tool). The repos in [[repos]] are never deleted. The log stays too. Hook
steps aren't undone. A package others depend on (e.g. Omarchy's) stays, and
so does a clone with something of yours in it. wipe carries on, and at the end
it names what stays and why (exit code 1).

Shows the list first, then asks you to type the hostname. Asks for sudo
when a tool has system files.

  -d  show the list and what would run, change nothing
  -v  show every step

Example:
  dotyard wipe -d
EOF
}

# Shows the help for dotyard update.
show_help_for_update() {
  cat <<'EOF'
dotyard update [-d] [-v] [--force] [--no-color]

Brings this machine up to date with the latest changes in the dotfiles
repo. When that brings a new release of the dotfiles repo, it ends with
the version change and what's new in it.

Then it runs your hooks. It also installs the missing fonts in [[fonts]] of
dotyard.conf, and clones the repos in [[repos]] that aren't there yet. When one
fails, the rest goes on and the exit code is 1. Repos that are there aren't
updated. Fonts are removed as in dotyard link: see dotyard link --help.

It also says when there is a newer dotyard, at most once a day; that one
comes with "dotyard self-update". The line check_for_updates = false under
[[settings]] in dotyard.conf turns this off.

  -d       show what's coming in and change nothing
  -v       show every step, including each hook as it runs
  --force  run the hooks with --force
  --no-color  show the banner without colour

Examples:
  dotyard update
  dotyard update -d
EOF
}

# Shows the help for dotyard self-update.
show_help_for_self_update() {
  cat <<'EOF'
dotyard self-update [--check] [--version X.Y.Z] [-d] [-v]

Update dotyard itself to its newest version on GitHub. If you changed
something in dotyard's own folder that is in the way, it stops and changes
nothing.

Only for a dotyard installed with the command from the README. From a
package or your own clone it changes nothing, and says which command to use.
"dotyard update" is for your dotfiles repo.

  --check          only say whether there is a newer version
  --version X.Y.Z  install that release, also when it is older. Not for a
                   dotyard from the README's command, which has no releases
  -d               show what would happen, change nothing
  -v               show every step

Examples:
  dotyard self-update
  dotyard self-update --check
EOF
}

# Shows the help for dotyard status.
show_help_for_status() {
  cat <<'EOF'
dotyard status [tool] [-v]

  dotyard status          every tool used here: CONFIG (required, tools
                           or - for not in dotyard.conf), INSTALLED, LINKED
  dotyard status nvim   one tool: package, command, where it's installed,
                           version, its hook, and each link (source,
                           symlink, problem)

Without a tool it ends with the folders in ~/.config that dotyard doesn't
manage: how many, and the first ten names. -v shows all names. Folders that
hold only caches or logs are left out.

Changes nothing, not even dotyard.conf: a tool installed or removed outside
dotyard shows up there after the next link or unlink.

Example:
  dotyard status nvim
EOF
}

# Shows the help for dotyard doctor.
show_help_for_doctor() {
  cat <<'EOF'
dotyard doctor [tool] [-v]
dotyard doctor fix [tool] [-d] [-v] [--force]

doctor shows what is wrong, one line for each problem, and changes nothing. A
problem that doctor fix can repair says so.
  dotyard doctor          dotyard.conf, the system, git, permissions, the
                           dotyard command, git signing, the ssh-agent, the
                           package, hook and links of every tool in
                           dotyard.conf, and the fonts and repos in it
  dotyard doctor nvim     one tool, with every check

It also notes what a reinstall would lose. These aren't problems:
  - packages you installed by hand that belong to no tool or font and aren't in
    [[packages]] of dotyard.conf, with the line to add
  - files in the dotfiles repo that git ignores and backup.conf doesn't list

doctor fix shows a list of what it will repair, asks once, and repairs it:
  - git, when it isn't installed
  - the package of a tool in dotyard.conf that wasn't installed here before
  - a link that is missing, or that leads to where the repo was before
  - a font in [[fonts]] that isn't installed, and a repo in [[repos]] that
    isn't there
  - a file with secrets that is older than its source in the repo. It asks
    about secrets that are new, as link does
  - the dotyard command in ~/.local/bin, and git's local.gitconfig
  - files and folders of dotyard that others can change or read
  - a theme line in dotyard.conf, which does nothing any more

It never guesses. A mistake in dotyard.conf, a name that can be a typing
mistake, a tool that you removed without dotyard, a file of yours in the place
of a link, something else in the folder of a repo, and a clone that isn't
complete are left for you. So is a repair that can't work now, such as
one that needs sudo or a network that isn't there. It says what you have to do.

A tool that is called fix: dotyard doctor fix is always the repair of
everything. For the tool, put its name after it: dotyard doctor fix fix, or
dotyard doctor fix fix -d to only look.

  -d       doctor fix: only show the list, change nothing
  -v       show what every tool resolves to on this machine, and the whole
           list when a note has more than ten names
  --force  doctor fix: don't ask. Needed without a terminal. Unlike in link,
           it doesn't skip backups

Exit code 1 when there is a problem, or when doctor fix leaves one. With -d,
doctor fix leaves them all.

Examples:
  dotyard doctor
  dotyard doctor fix
  dotyard doctor fix nvim
EOF
}

# Shows the help for dotyard backup.
show_help_for_backup() {
  cat <<'EOF'
dotyard backup <folder> [-d] [--force]

Copy the files listed in config/dotyard/backup.conf, in your dotfiles repo, to
a new or empty folder, with their permissions and owners. Also saves the
output of the commands listed there, such as database dumps, and writes
checksums (SHA256SUMS) and a guide (RESTORE.md). dotyard's own settings folder
is always included.

The backup holds passwords and keys as plain text. Only you can open the
folder, but anyone who has the drive can get in: keep it somewhere safe.

Asks for sudo when some of the files aren't yours. Refuses a folder in the
dotfiles repo, and a drive that can't keep permissions or links (FAT, exFAT).

Shows the commands from backup.conf, and asks once before it runs them. Without a
terminal, such as from a timer, it shows them and goes on.

Exit code 1 when something couldn't be copied.

  -d  show what would be copied, change nothing (doesn't ask for sudo)
  --force  don't ask before running the commands from backup.conf

Example:
  dotyard backup /mnt/drive/laptop
EOF
}

# Shows the help for dotyard restore.
show_help_for_restore() {
  cat <<'EOF'
dotyard restore <folder> [-d]

Put the files of a backup back where they were. Run it on a new system after
cloning your dotfiles repo, and before dotyard link. Clone it with git clone,
not with dotyard init: init writes a new dotyard.conf, and restore then skips
the older one in the backup, with your list of tools.

  1. Checks the checksums. A damaged or changed backup is refused.
  2. Shows the files that aren't yours or are outside your home folder, and
     asks before restoring those (with sudo).
  3. Restores the files with their permissions and owners. An older file here
     is replaced.
  4. Lists what it skipped, such as files that are newer here.

Saved command output, such as database dumps, isn't loaded: do that yourself.

  -d  show what would be restored, change nothing (doesn't ask for sudo or
      check the checksums)

Example:
  dotyard restore /mnt/drive/laptop
EOF
}

# Shows the help for dotyard list.
show_help_for_list() {
  cat <<'EOF'
dotyard list aliases|functions|tools

Names only, one per line, so it pipes into fzf or grep:
  aliases     every alias in config/shell/aliases, sorted, each once
              (the ones set only for zsh or only for bash too)
  functions   every function in config/shell/functions/, sorted
  tools       every tool, in alphabetical order

Changes nothing.

Examples:
  dotyard list aliases | fzf
  dotyard list tools | grep -c .
EOF
}

# Shows the help for dotyard info.
show_help_for_info() {
  cat <<'EOF'
dotyard info

Show what to know about dotyard on this machine:
  - its version, how it was installed, and the version of your dotfiles repo
  - the platform, and the package managers it found
  - where the settings, the dotfiles repo, the manifest, the hooks, the log,
    the state and the backups are
  - the DOTYARD_* environment variables it reads, with their values

Changes nothing and writes no log.
EOF
}

# Shows the help for dotyard gen-completions.
show_help_for_gen_completions() {
  cat <<'EOF'
dotyard gen-completions bash|zsh|fish

Print a script that lets the Tab key complete dotyard's commands and flags, and
the names of your tools. A dotyard package already comes with it, except on
Scoop: there you add the line for bash yourself.

  bash   add this line to ~/.bashrc:
           eval "$(dotyard gen-completions bash)"
  zsh    add this line to ~/.zshrc, after the line with compinit:
           source <(dotyard gen-completions zsh)
  fish   run this once, and again after an update of dotyard:
           mkdir -p ~/.config/fish/completions
           dotyard gen-completions fish > ~/.config/fish/completions/dotyard.fish

Changes nothing and writes no log.
EOF
}
