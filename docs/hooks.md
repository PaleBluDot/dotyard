# Hooks

A hook is a script that does what a [manifest](manifest.md) can't: add a package
repo, install from a GitHub release, or start a service. It runs after its tool's
package and links, on every `dotyard link` and `dotyard update`, and in the
interactive setup.

> The `dotyard` script doesn't run hooks from these two folders yet, or read
> their platforms line. This page is the interface it will follow.

## Where hooks live

| Folder | Whose |
|---|---|
| `hooks/` in dotyard | General ones, updated with dotyard |
| `~/.config/dotyard/hooks/` | Yours |

The file is named after its tool: `hooks/<tool>.sh`, `<tool>.py`, `<tool>`, and so
on. Keep one per tool in each folder. When a tool has both, dotyard's runs first
and then yours. If dotyard's fails, yours doesn't run.

A tool can be only a hook, with no manifest and no config folder.

### Turn off a general hook

> The `dotyard` script doesn't read `dotyard.conf` yet. It still uses
> `~/.config/dotyard/config.yml`.

In `~/.config/dotyard/dotyard.conf`:

```ini
[[hooks]]
bash = off
```

`off` is the only value. Your own hook for that tool still runs. To replace a
general hook, turn it off and write your own.

## Any language

A `.sh` file runs with `bash`. Any other file needs a `#!` line and permission to
run (`chmod +x`).

## The platforms line

A comment in the first 30 lines says where the hook runs:

```bash
# platforms: debian fedora
```

- The names are `arch`, `debian`, `fedora`, `mac`, `windows`, `linux` (all three
  Linux ones) and `all`, with spaces between them.
- Other languages use their own comment mark, such as `// platforms: mac`.
- On other platforms the hook doesn't run.
- It also makes the tool available there, even without a package. Warp has no
  `apt` line in its manifest, but its hook lists `debian`.
- dotyard's own hooks must have this line. In yours, leaving it out means `all`.

## What a hook gets

**Arguments**, only the ones given to dotyard:

| Argument | What the hook should do |
|---|---|
| `--dry-run` | Say what it would do. Change nothing and never call sudo |
| `--verbose` | Print more, if it has more to say |
| `--force` | Don't ask, and don't keep backups |

Ignore arguments you don't know, so a newer dotyard can add some.

**Environment variables:**

| Variable | Value |
|---|---|
| `DOTYARD_REPO` | Full path of the dotfiles repo |
| `DOTYARD_PLATFORM` | `arch`, `debian`, `fedora`, `mac` or `windows` |
| `DOTYARD_COMMAND` | `link`, `update` or `interactive` |
| `DOTYARD_TOOL` | The tool's name |
| `PKG_MANAGER` | The system's package manager: `pacman`, `apt`, `dnf`, `brew` or `winget` |

**Input:** none. A hook can't ask questions through standard input.

## What a hook gives back

| Output | What dotyard does with it |
|---|---|
| Nothing | Nothing changed |
| `next: <text>` | Lists the text under Next steps at the end, for you to do by hand |
| Any other line | Shows it, logs it, and counts the tool as changed |

Errors on standard error are handled the same way as normal output.

| Exit code | Meaning |
|---|---|
| `0` | Fine, also when a `next:` line leaves something for you |
| Anything else | The tool failed. The other tools still run |

A hook runs again and again, so check first and print nothing when there is
nothing to do.

## Example

```bash
#!/usr/bin/env bash
#
# My hook for bat: rebuilds its theme cache when a theme changed.
#
# platforms: linux mac

set -euo pipefail

dry_run=false
for argument in "$@"; do
  if [[ $argument == --dry-run ]]; then
    dry_run=true
  fi
done

themes_folder="$DOTYARD_REPO/config/bat/themes"
theme_cache="$HOME/.cache/bat/themes.bin"

# Nothing newer than the cache: nothing to do.
if [[ ! -d $themes_folder || $theme_cache -nt $themes_folder ]]; then
  exit 0
fi
if [[ $dry_run == true ]]; then
  echo "dry run, would run: bat cache --build"
  exit 0
fi
bat cache --build >/dev/null
echo "bat: rebuilt the theme cache"
```

## Hooks that come with dotyard

| Hook | Platforms | What it does |
|---|---|---|
| `aether` | linux | Installs the latest release where there is no package, and keeps its files the same in the repo and on the machine. When a file changed on both sides, it changes neither and says so |
| `bash` | all | Moves a `~/.bash_profile` that hides the linked `~/.profile` to `~/.bash_profile.bak` |
| `cspell` | all | Installs cspell (in `~/.local`) and its dictionaries with npm |
| `espanso` | all | Installs it on Debian and Fedora, and starts it at boot |
| `massCode` | debian fedora | Installs the AppImage |
| `superfile` | debian fedora | Installs it from Terra on Fedora, and the latest release on Debian |
| `warp` | debian fedora | Adds Warp's package repo and installs it |

The programs that `aether`, `espanso` (on Debian), `massCode` and `superfile` (on
Debian) download come over HTTPS from the projects' own GitHub releases.
`superfile` is checked against the checksums published with its release. The
checksums of the other three are not checked.
