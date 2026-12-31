# Backup and restore

For a reinstall: back up, install the new system, restore, then let dotyard set
up the rest.

```bash
dotyard backup /mnt/drive/laptop     # on the old system
dotyard restore /mnt/drive/laptop    # on the new one, before dotyard link
dotyard link
```

Before the restore, get your dotfiles repo with `git clone <address> <folder>`, in the
folder where it was. Don't use `dotyard init` for that: it writes a new `dotyard.conf`, and
restore then skips the older one in the backup, with your list of tools.

Add `-d` to either one to see what it would do. That changes nothing and never
asks for sudo.

> A backup holds your passwords and keys as plain text. Only you can open the
> folder, but anyone who has the drive can get in. Keep it somewhere safe, or on
> an encrypted drive.

## What is backed up

You keep the list in your dotfiles repo, in `config/dotyard/backup.conf`:

```ini
[[ssh]]
path = ~/.ssh
path = ~/.gnupg

[[network]]
machines = laptop
path = /etc/NetworkManager/system-connections

[[postgres]]
machines = server old-server
command.all-databases.sql = sudo -u postgres pg_dumpall
```

| Line | What it does |
|---|---|
| `path` | A file or folder to copy, with one line for each. It starts with `~/` or `/`. Wildcards don't work. |
| `command.<name>` | A command to run, with Bash. Its output is saved in a file with this name. Put a long one in a script. |
| `machines` | Only back this up on these machines, with spaces between them, by the name `uname -n` prints, up to the first dot. Without it: on every machine. |

The name in the brackets can be anything made of letters, digits, dots, `-` and
`_`. It doesn't have to be a tool in your manifest. Comments, spaces and quotes work
as in [the other `.conf` files](manifest.md#the-format). With a mistake in the list,
nothing is backed up and dotyard shows the lines.

- When the list has commands for this machine, dotyard shows them all and asks once
  before it runs them: your dotfiles repo can have commands that somebody else wrote.
  With no as the answer, nothing is backed up. `--force` skips the question. Without a
  terminal, as in a timer, dotyard shows them and goes on.
- dotyard's own settings folder, `~/.config/dotyard`, is always included. It
  doesn't have to be on the list.
- A file that git ignores in your dotfiles repo can be on the list too. `dotyard
  doctor` names the ones that aren't, because a reinstall would lose them.
- A link is copied as a link. When a folder above a file is a link, the file is
  saved at the place where it really is.
- Something on the list that isn't on this machine gives a warning.
- When copying a file or running a command fails, the rest still goes on. The
  backup then ends with exit code 1 and says that it isn't complete.
- sudo is only used when some of the files belong to someone else.

## The folder

The folder has to be new or empty, so an older backup is never overwritten. It
can't be inside your dotfiles repo. The drive has to keep permissions, owners
and links. dotyard tries that out first, and refuses FAT and exFAT drives.

| Path | What it holds |
|---|---|
| `files/` | Every file at its full path, such as `files/etc/hosts` |
| `commands/` | The saved output, as `commands/<entry>/<name>` |
| `file-list.tsv` | The permissions, owner and path of everything in `files/` |
| `RESTORE.md` | How to put it back, also without dotyard |
| `SHA256SUMS` | A checksum of every other file. Without it, the backup never finished. |

## What restore does

1. It checks every checksum, and that `file-list.tsv` matches `files/`. A backup
   that is damaged, or where files were added, removed or moved, is refused
   before anything is restored.
2. It lists the files that aren't yours or are outside your home folder, and
   asks once whether to restore them. No answer means no.
3. It puts the files back, with their permissions and owners. Owners go by name,
   because their numbers can change with a reinstall.
4. It lists what it skipped and why. The copies stay in the backup.

Skipped are:

- files that are newer on this machine. A new system makes some of these itself,
  such as `~/.bashrc` and `/etc/fstab`. An older file is replaced, without
  keeping it.
- files that are already in your dotfiles repo
- files where something else is in the way: a folder, or a link in its place or
  above it. That is why restore goes before `dotyard link`.
- files whose owner doesn't exist here. That one counts as a failure (exit code
  1). Install the program that makes that user and run restore again.

Good to know:

- Paths stay the same, so the new system needs the same user name and home
  folder.
- Folders that exist already keep the permissions they have.
- Don't restore system files, or files of other users, while someone you don't trust
  is logged in on that computer. While root writes the files, that person could swap
  a folder of their own for a link, and so change files that aren't theirs.
- Saved command output, such as a database dump, isn't loaded. Do that yourself.
- The checksums find damage. They can't prove who made a backup, so only restore
  one you trust.
