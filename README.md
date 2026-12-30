# dotyard

A dotfiles manager written in Bash. It installs your tools and links their
configs into place, from a dotfiles repo you own.

> **Status: early.** This is a port of `dotfiles.sh` from
> [PaleBluDot/dotfiles](https://github.com/PaleBluDot/dotfiles), under its own
> name. It still expects that repo's layout. What comes next is in
> [docs/plan.md](docs/plan.md).

## Install

Linux and macOS. dotyard runs from a clone of this repo, until there are releases
to download:

```bash
git clone https://github.com/PaleBluDot/dotyard.git ~/.local/share/dotyard
mkdir -p ~/.local/bin
ln -s ~/.local/share/dotyard/dotyard ~/.local/bin/dotyard
```

`~/.local/bin` has to be on your `PATH`. To update dotyard later:

```bash
git -C ~/.local/share/dotyard pull --ff-only
```

**While this repo is private**, log in with the
[GitHub CLI](https://cli.github.com) and run `gh auth setup-git` first.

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
- While this repo is private, the command gives a 404.

To see what it would do first:

```powershell
& ([scriptblock]::Create((irm https://github.com/PaleBluDot/dotyard/releases/latest/download/bootstrap.ps1))) -DryRun
```

## First run

dotyard needs a clone of your dotfiles repo. It looks in
`~/Projects/github.com/PaleBluDot/dotfiles`. If yours is somewhere else, set
`DOTYARD_REPO` to that folder in your shell's startup file.

```bash
dotyard doctor      # check that everything it needs is there
dotyard link -dv    # show what it would install and link
dotyard             # interactive setup
```

## Commands

```text
dotyard                  interactive setup
dotyard link [tool…]     install tools and link their configs
dotyard unlink [tool…]   remove tools and their links
dotyard add <tool…>      copy a config from ~/.config into your dotfiles repo
dotyard remove <tool…>   take a tool out of your dotfiles repo
dotyard update           bring this machine up to date with your dotfiles repo
dotyard status [tool]    what's installed and linked
dotyard doctor [tool]    check the setup and fix what it can
dotyard list <what>      list aliases, functions or tools
dotyard wipe             undo everything dotyard set up here
dotyard backup <folder>  copy the files listed in your backup.yml to a folder
dotyard restore <folder> put the files of a backup back
dotyard info             show the version, the platform and where files are
dotyard gen-completions  print the Tab completions for bash, zsh or fish
```

`-d` shows what would happen, `-v` shows every step, and `--force` skips the
questions and the backups. `dotyard <command> --help` has the details.
[docs/backup.md](docs/backup.md) is about backing up and restoring.

## Files

| What | Where |
|---|---|
| Your settings and tools | `~/.config/dotyard/config.yml` |
| Log | `~/.local/state/dotyard/dotyard.log` |
| Backups of system files | `/var/lib/dotyard/backup` |

## Development

The code is in `src/`, as small files that are combined into one for releases. See
[docs/development.md](docs/development.md), and
[docs/testing.md](docs/testing.md) for the tests.

## License

None for now.
