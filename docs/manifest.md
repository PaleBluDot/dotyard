# Manifests

A manifest tells dotyard how to install one tool and where its config goes.
dotyard ships one per tool, in `manifests/<tool>.yml`, and only for tools where
the defaults are wrong.

> The `dotyard` script doesn't read these files yet. This page is the format it
> will follow.

## The defaults

A tool is a folder (or a single file) in your dotfiles repo's `config/`. Without
a manifest, dotyard:

- links `config/<name>` to `~/.config/<name>`
- installs a package called `<name>` with the system's own package manager
- looks for a command called `<name>` to see if it is installed

For each field, the first of these that has it is used:

1. `manifests:` in your `~/.config/dotyard/config.yml`
2. dotyard's `manifests/<tool>.yml`
3. the default

## Example

```yaml
# fd, a simpler find.
version: 1
package:
  pacman: fd
  apt: fd-find
  dnf: fd-find
  brew: fd
  winget: sharkdp.fd
command:
  apt: fdfind
links:
  ignore: $HOME/.config/fd/ignore
```

## Fields

| Field | Value | Without it |
|---|---|---|
| `version` | `1`, the format's version. Required | |
| `package` | Package manager → what to install | The tool's name, with the system's package manager |
| `command` | The command that shows it is installed: a name, or package manager → name | The tool's name |
| `links` | Path in the tool's folder → destination | The whole folder, to `~/.config/<name>` |
| `clone` | Git repo → destination | Nothing to clone |
| `priority` | `high`: installed before the other tools | Normal order |
| `gui` | `true`: skipped on a machine with no graphical session | Used everywhere |
| `platforms` | The only platforms the tool is for | Every platform |

### package

| Platform | Package managers, in the order they are tried |
|---|---|
| `arch` | `pacman`, `yay`, `paru` |
| `debian` (and Ubuntu) | `apt` |
| `fedora` | `dnf` |
| `mac` | `brew` |
| `windows` | `winget`, `choco`, `scoop` |
| Every platform, after the ones above | `mise`, `cargo`, `npm` |

**With `package:`, only the package managers it lists can install the tool.**
There is no fallback to the tool's name. A tool with only `brew:` is not
available on Debian, unless its [hook](hooks.md) covers Debian. Without
`package:`, the tool's name is used with the system's package manager (the first
one in each row).

The value is one of these:

```yaml
package:
  apt: glow                               # one package
  pacman: [glow, glow-fish-completion]    # several, installed together
  brew: ~                                 # part of the OS: only check the command
```

- Entries are alternatives. Only the first one that works on the machine is used.
- AUR packages go under `yay` or `paru`. Both also install normal pacman
  packages, so a list that mixes the two goes there as well.
- A `pacman` package that isn't in the machine's repos is tried in the AUR.
- `package: {}` means no package manager has it: only the hook can install it.

### command

```yaml
command: spf          # the same everywhere

command:
  apt: batcat         # with apt; the tool's name with the others
```

### links

The left side is a path in `config/<tool>/`:

| Path | Means |
|---|---|
| `.` | The whole folder (or the file, when the tool is a single file) |
| `config.yml` | `config/<tool>/config.yml` |
| `../shell/profile` | `config/shell/profile`, in another folder of `config/` |

`../` is allowed only once, at the start.

The right side starts with `$HOME/` or `~/`, or is a full path. It can differ per
platform: `arch`, `debian`, `fedora`, `mac`, `windows`, or `linux` for all three
Linux ones. `arch` wins over `linux`. A platform that isn't listed gets no link.

```yaml
links:
  .: $HOME/.config/example
  ../shell/profile: $HOME/.profile
  env:
    linux: $HOME/.config/go/env
    mac: $HOME/Library/Application Support/go/env
```

- `links:` replaces the default link. Add `.` to keep it.
- `links: {}` links nothing.
- A path your repo doesn't have is skipped, because a manifest can't know which
  files you keep.
- A destination outside the home folder becomes a copy owned by root.
- A file with `op://` references is filled in from 1Password.

### clone

```yaml
clone:
  ohmyzsh/ohmyzsh: $HOME/.config/zsh/oh-my-zsh      # from GitHub
  https://example.com/repo.git: $HOME/example       # from anywhere else
```

### platforms

```yaml
# tmux has the same package name everywhere, but doesn't run on Windows.
version: 1
platforms: [linux, mac]
```

Use it when the package name is the default. A tool that needs `package:` is
already limited by the package managers it lists.

A tool is available on a platform when `platforms:` allows it (or isn't there),
and a package manager or the tool's hook covers it.

## Your own changes

Put them in `~/.config/dotyard/config.yml`, with the same fields and no
`version:`. A field you write replaces that whole field, and the others stay:

```yaml
manifests:
  git:
    links:
      gitconfig: $HOME/.gitconfig
  my-own-tool:
    package:
      brew: my-tap/tools/my-own-tool
```

## Check the files

```bash
scripts/check-manifests
```

It needs [yq v4](https://github.com/mikefarah/yq). It reports unknown fields,
package managers and platforms, values of the wrong type, fields that only repeat
a default, and hooks without a platforms line.
