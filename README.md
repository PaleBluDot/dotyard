# dotyard

A dotfiles manager in one Bash script. It installs your tools and links their
configs into place, from a dotfiles repo you own.

> **Status: early.** This is a port of `dotfiles.sh` from
> [PaleBluDot/dotfiles](https://github.com/PaleBluDot/dotfiles), under its own
> name. It still expects that repo's layout. What comes next is in
> [docs/plan.md](docs/plan.md).

## Install

Linux and macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/PaleBluDot/dotyard/main/dotyard | bash
```

This puts dotyard in `~/.local/share/dotyard` and links the command at
`~/.local/bin/dotyard`. It installs git first if it's missing. Run it again to
update dotyard.

To see what it would do first:

```bash
curl -fsSL https://raw.githubusercontent.com/PaleBluDot/dotyard/main/dotyard | bash -s -- --dry-run
```

**While this repo is private**, the commands above return a 404. With the
[GitHub CLI](https://cli.github.com) logged in, use this instead:

```bash
gh auth setup-git
gh api -H "Accept: application/vnd.github.raw" repos/PaleBluDot/dotyard/contents/dotyard | bash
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
```

`-d` shows what would happen, `-v` shows every step, and `--force` skips the
questions and the backups. `dotyard help <command>` has the details.

## Files

| What | Where |
|---|---|
| Your settings and tools | `~/.config/dotyard/config.yml` |
| Log | `~/.local/state/dotyard/dotyard.log` |
| Backups of system files | `/var/lib/dotyard/backup` |

## License

None for now.
