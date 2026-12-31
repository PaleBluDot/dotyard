# dotyard

A dotfiles manager written in Bash. It installs your tools and links their
configs into place, from a dotfiles repo you own.

> **Status: early.** This is a port of `dotfiles.sh` from
> [PaleBluDot/dotfiles](https://github.com/PaleBluDot/dotfiles), under its own
> name. It still expects that repo's layout. What comes next is in
> [docs/plan.md](docs/plan.md).

## Install

Linux and macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/PaleBluDot/dotyard/main/install | bash
```

Then start with `dotyard init`.

That is all a new computer needs. It goes straight on into the setup: it asks which
dotfiles repo to use (or starts a new one), where to put it, which tools you want, your
login shell, and your name and email for git. It installs and links no tool until you say
yes. To skip the question about the repo, put it at the end: `... | bash -s -- owner/repo`.

The command downloads this repo to `~/.local/share/dotyard`, with the manifests in it,
and links the command `~/.local/bin/dotyard`. It installs git first if it's missing. If
`~/.local/bin` isn't on your `PATH`, it tells you how to add it. Anything else that is
already in those two places stays, and the installer says so.

On a Mac, install [Homebrew](https://brew.sh) first: dotyard installs your tools with it.

To test the branch `dev`:

```bash
curl -fsSL https://raw.githubusercontent.com/PaleBluDot/dotyard/dev/install | DOTYARD_BRANCH=dev bash
```

To update dotyard later:

```bash
dotyard self-update            # --check only says whether there is a newer one
```

`dotyard update` is for your dotfiles repo, but it mentions a new dotyard at most
once a day. To turn that off, set `check_for_updates` to `false` in your settings
file (see [Files](#files)).

### Windows

In PowerShell, once there is a release:

```powershell
irm https://github.com/PaleBluDot/dotyard/releases/latest/download/bootstrap.ps1 | iex
```

This installs Git for Windows if it's missing, then downloads dotyard, checks it
and starts its installer. Use dotyard in Git Bash afterwards. It doesn't use WSL.

- Turn on **Developer Mode** in Windows Settings first. Windows needs it to let
  dotyard make symlinks.
- You don't need admin rights. If your account has them, Windows may ask for
  permission while Git installs.
- `dotyard self-update` is untested on Windows. If it fails, run the installer
  again: that updates dotyard too.

To see what it would do first:

```powershell
& ([scriptblock]::Create((irm https://github.com/PaleBluDot/dotyard/releases/latest/download/bootstrap.ps1))) -DryRun
```

## Getting started

The install command above does all of this. These are the separate steps, for later:

1. **Install** dotyard, as above.

2. **Get your dotfiles repo** on this machine:

   ```bash
   dotyard init owner/repo     # clone it. A full git address works too
   dotyard init                # or: let it ask. Enter starts a new, empty repo
   ```

   Without an address it asks where to put the repo. With one it goes in `~/dotfiles`,
   or in the folder you name with `--path`. Is it on
   this machine already? Then use `dotyard init --path <folder>`. A private repo
   works through your own `gh` or git login. dotyard never pushes, and never
   changes a folder that is already there.

3. **Choose your tools** on the setup screen. `dotyard init` goes straight on to it,
   also when the repo is there already. Nothing changes until you say yes, and you
   can come back to it at any time:

   ```bash
   dotyard setup               # "dotyard" alone does the same
   ```

In a new repo, setup offers every tool that dotyard knows. Put a config of your own in it
with `dotyard add <tool>`. If something doesn't work, `dotyard doctor` shows
what is wrong, `dotyard doctor fix` repairs what it can, and `dotyard link -dv` shows
what link would do.
[docs/hooks.md](docs/hooks.md) is about adding your own steps for a tool.

dotyard remembers the place of your repo in its settings. It looks at the
environment variable `DOTYARD_REPO` first, then at the `repo` setting, then in
`~/dotfiles`.

## Commands

```text
dotyard init [address]   get your dotfiles repo, then start setup
dotyard setup            choose your tools, login shell and fonts (or just: dotyard)
dotyard config <action>  show or change your settings: get, set, print, path
dotyard link [tool…]     install tools and link their configs
dotyard unlink [tool…]   remove tools and their links
dotyard add <tool…>      copy a config from ~/.config into your dotfiles repo
dotyard remove <tool…>   take a tool out of your dotfiles repo
dotyard archive <tool…>  put away tools you no longer use
dotyard update           bring this machine up to date with your dotfiles repo
dotyard self-update      update dotyard itself
dotyard status [tool]    what's installed and linked
dotyard doctor [tool]    show what is wrong; dotyard doctor fix repairs it
dotyard list <what>      list aliases, functions or tools
dotyard wipe             undo everything dotyard set up here
dotyard backup <folder>  copy the files listed in your backup.conf to a folder
dotyard restore <folder> put the files of a backup back
dotyard info             show the version, the platform and where files are
dotyard gen-completions  print the Tab completions for bash, zsh or fish
```

`-d` shows what would happen, `-v` shows every step, and `--force` skips the
questions and the backups. It never deletes a folder of yours, and `dotyard setup`
always asks before it changes anything. `dotyard <command> --help` has the details.
[docs/backup.md](docs/backup.md) is about backing up and restoring.

## Files

| What | Where |
|---|---|
| Your settings and tools | `~/.config/dotyard/dotyard.conf` |
| Log | `~/.local/state/dotyard/dotyard.log` |
| Backups of system files | `/var/lib/dotyard/backup` |

## Development

The code is in `src/`, as small files that are combined into one for releases. See
[docs/development.md](docs/development.md), and
[docs/testing.md](docs/testing.md) for the tests.

## License

None for now.
