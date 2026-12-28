# dotyard

A dotfiles manager written as a pure Bash script. No Node, no Python, no
build step: one script you can read, run on a fresh machine and trust.

> **Status: just started.** Nothing is built yet. This README says what the
> tool is for, so the first commits have something to answer to.

## What it is

`dotyard` links your configs into place and installs the tools they belong
to, from a config repo you own. It replaces `dotfiles.sh` from
[PaleBluDot/dotfiles](https://github.com/PaleBluDot/dotfiles), which is
growing into something that deserves its own repo.

The tool knows nothing about one person's setup. Your configs, manifest and
hooks stay in your own repo, and `dotyard` only reads them.

## Goals

- **Pure Bash.** Bash 3.2 and newer, so macOS's own `/bin/bash` works.
- **Runs anywhere:** Linux, macOS and Windows (through Git Bash).
- **Interactive setup** with checkbox lists and a progress display.
- **Safe to try:** `--dry-run`, `--verbose` and `--force` everywhere.
- **Easy to package** for the distro repositories later.

## Planned layout

```text
dotyard           the script
tests/            container tests (Bash 3.2, Debian, Fedora, Arch)
```

The layout will change as the tool takes shape.

## License

Not chosen yet.
