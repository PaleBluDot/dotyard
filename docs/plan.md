# dotyard plan

Updated 2026-12-30. This is the only active plan. It combines the ten older
documents in the docs archive, the vault note `tool-split.md`, the README,
and how `dotfiles.sh` v2.31.0 works today.

Where the sources disagree, the newest decision wins. The biggest change is
from 2026-12-27: dotyard is a pure Bash script, not TypeScript or Node.

> **2026-12-30, from Pavel's review of pull request 1:** the first version is a
> straight port of `dotfiles.sh` in one script file. It behaves the same, so it
> can be checked against daily use. Version numbers start over, so v3.0.0 below
> means the improved version that follows the port. How versions and updates
> work still has to be designed.

**Contents:** [Goal](#1-goal) · [Decisions](#2-decisions-made) ·
[Split](#3-what-goes-where) · [Input files](#4-what-dotyard-reads) ·
[Commands](#5-commands) · [Behaviour](#6-how-it-behaves) ·
[Hooks](#7-hooks) · [Platforms](#8-platforms-and-first-run) ·
[Setup screen](#9-interactive-setup) · [New features](#10-new-features) ·
[Tests](#11-tests) · [Releases](#12-repo-and-releases) ·
[Packaging](#13-packaging) · [Steps](#14-steps) ·
[Open questions](#15-still-to-decide) · [Left out](#16-dropped-or-later) ·
[Other work](#17-work-outside-dotyard) ·
[Review notes](#18-notes-from-the-first-review)

## 1. Goal

A public tool, like stow or chezmoi, that installs tools and links their
configs from a dotfiles repo you own. It knows nothing about any one person's
setup, and the long-term goal is to be in the official distro repos.

It replaces `dotfiles.sh` in `PaleBluDot/dotfiles` (about 5,700 lines, in daily
use). `dotfiles.sh` keeps running every machine until dotyard can do everything
it does.

Pavel directs the work and does the system design. Claude writes the code. It is
done the way a larger organisation would: man pages, solid logging, native
packages, shell completions, and written records of design decisions.

## 2. Decisions made

| Decision | When |
|---|---|
| Pure Bash. No Node or Python. Small files in `src/`, combined into one file for releases | 2026-12-27, 2026-12-30 |
| Works on Bash 3.2, so macOS's own `/bin/bash` is enough | README |
| Runs on Linux, macOS, and Windows through Git Bash. No WSL | README |
| Its own repo, separate from the configs | 2026-10-23 |
| Private at first, public later | 2026-10-28 |
| Setup is interactive: you choose what each machine gets | 2026-10-28 |
| Hooks are the extension system, and can be in any language | 2026-10-28 |
| `theme-set` stays in the dotfiles repo's `bin/`, and dotyard has its own copy built in | 2026-10-28, 2026-12-30 |
| The first version is a straight port of `dotfiles.sh`: same behaviour, as small files in `src/`, combined into one file for releases | 2026-12-30 |
| Version numbers start over instead of going on to v3.0.0 | 2026-12-30 |
| Pavel does the system design, Claude writes the code | 2026-12-30 |
| Runs also show up in `journalctl`, so a server can send them to Graylog | 2026-12-30 |
| mise, npm, cargo and other language tools are package manager options | 2026-12-30 |
| Folders in `config/` are the tools. dotyard ships a manifest per tool, and the user changes locations in `config.yml` | 2026-12-30 |
| Manifests list packages by package manager, not by platform | 2026-12-30 |
| General hooks ship with dotyard. Personal ones live in `~/.config/dotyard/hooks/` | 2026-12-30 |
| Every commit on `main` is signed, with no bypass | 2026-12-28 |
| No license for now | 2026-12-27 |
| The name is `dotyard`. It shares no files, folders, commands or environment variables with `dotfiles` | 2026-12-30 |

## 3. What goes where

| dotyard | dotfiles |
|---|---|
| `dotfiles.sh`, renamed `dotyard` | `config/`, every tool's config |
| `bootstrap.ps1` and the `curl … \| bash` install | `manifest.yml`, your tools |
| Help, man page, completions, tests, docs | `hooks/`, your hooks |
| Release setup and changelog | `bin/`, including `theme-set` |
| Manifest reference and an example manifest | A small installer: clone the repo, install dotyard, run `dotyard init` |

### Personal parts to take out of the script

Today's script contains these. They move into hooks in the dotfiles repo, or
run only when the dotfiles repo has the files for them:

- the hard-coded `PaleBluDot/dotfiles` URL and clone path
- Omarchy theme rendering and the theme step in setup
- git signing through 1Password's `op-ssh-sign`
- keeping `~/.config/op` readable only by its owner
- the `opsignin` lookup in `config/shell/functions/`
- `list aliases` and `list functions`, which expect `config/shell/`

## 4. What dotyard reads

> **Changing (2026-12-30):** the new version has one small manifest per tool,
> and only when the defaults are wrong. See
> [Manifest per tool](#manifest-per-tool). The rest of this section describes
> the current script.

Your dotfiles repo needs no changes for the first version:

```text
config/<tool>/                    configs
config/dotfiles/manifest.yml      every tool, on every platform
config/dotfiles/hooks/<tool>.sh   optional extra steps
~/.config/dotyard/config.yml      what this machine uses (not in the repo)
~/.local/state/dotyard/           log and state
```

- `manifest.yml` gets a `version: 1` line, so a dotyard that is too old or too
  new refuses with a clear message.
- The dotfiles repo is found from `DOTYARD_REPO`, then `repo:` in `config.yml`,
  then by asking.
- On the first run, the tool lists and settings are copied from
  `~/.config/dotfiles/config.yml`. That file is left alone, so dotyard and the
  old script never share a config, log or backup folder.

### Manifest fields today

| Field | Meaning |
|---|---|
| `package` | Name per platform: `all`, `arch`, `debian`, `fedora`, `mac`, `windows`, or `linux`. A list installs several together; `~` means nothing to install; `aur/<name>` comes from the AUR |
| `command` | The command that shows it is installed, when it isn't the tool's name |
| `links` | Path in `config/` → destination, with other destinations per platform |
| `clone` | Git repos to clone, and where |
| `priority: high` | Installed before the others |
| `gui: true` | Skipped on machines with no graphical session |

Three things are worked out from the files, with nothing to write: a
destination outside `$HOME` becomes a root-owned copy, a copied systemd unit
with `[Install]` is enabled, and a file with `op://` references is filled in
from 1Password.

`config.yml` holds `tools:`, `required:` and `shell:` for one machine. It
follows what is really installed.

## 5. Commands

> **Later (2026-12-30):** model the command line on atuin's. The current script
> is merged and checked first.

| Command | What it does |
|---|---|
| `dotyard` | Interactive setup |
| `init <git-url>` | **New.** Clone a dotfiles repo and start setup. Also starts an empty repo, or adopts an existing `~/.config` |
| `link [tool...]` | Install, link, clone, run the hook. No tool = everything in `config.yml` |
| `unlink [tool...]` | Remove the package, clones and links, and put backups back |
| `add` / `remove <tool...>` | Adopt a config folder into the repo, or undo that |
| `update` | Pull the dotfiles repo, run hooks, show what changed |
| `self-update` | **New.** Update dotyard itself, and announce new releases |
| `status [tool]` | What is installed and linked |
| `doctor [tool]` | Check what dotyard needs and fix what it can |
| `list <type>` | Names only, for piping |
| `backup` / `restore` | **New.** See [New features](#10-new-features) |
| `wipe` | Undo everything on this machine, after typing the hostname |
| `help [command]` | Overview, or help for one command |

Flags work anywhere on the line: `-d`/`--dry-run`, `-v`/`--verbose`,
`--force`, `--required`, `--no-color`, `--version`.

## 6. How it behaves

### Conflicts when linking

| What is in the way | What happens |
|---|---|
| Nothing | Link it |
| Already our link | Say "already linked" |
| A real file | Ask, back it up to `<file>.bak`, link it |
| A real folder | Warn and leave it alone |
| A link to somewhere else | Ask, then replace it |

`--force` means no questions **and** no backups. An existing `.bak` is never
overwritten, and `unlink` puts it back.

### Safety

- `--dry-run` changes nothing and never calls sudo, in the script or in hooks.
- Never delete or replace anything the dotfiles repo tracks, even through a
  linked parent folder and even with `--force`.
- `unlink` removes only the package, never its dependencies.
- `remove` and `unlink` refuse a required tool unless `--force` is given.
- `add` leaves the manifest's comments, blank lines and other entries alone.
  `add` and `remove` clean up tool names the same way.
- Root work is grouped, so one `link` asks for the sudo password once.

### Secrets

No secret is ever committed. Files hold `op://` references, are filled in with
`op inject`, and are written outside the repo readable only by you. If 1Password
is missing or locked, that file is skipped, and the exact command to run later
is listed under Next steps.

### Output and logging

- One failed tool doesn't stop the rest. A summary lists what worked and what
  failed, and the exit code is non-zero on failure.
- One line per tool. `-v` shows every step.
- Errors and warnings go to stderr, everything else to stdout.
- Every run is logged in full, with times, under `~/.local/state/dotyard/`.
- Things to do by hand are collected under Next steps at the end.
- **New:** runs are also sent to the system journal, so `journalctl` shows them
  and a server that forwards its journal to Graylog picks them up. macOS and
  Windows have no journal, so the log file stays.

### Speed

Read YAML once per run and ask the package manager for its list once. That took
the old setup screen from about 3 minutes to 3.4 seconds. The one-call package
list exists for pacman only; apt, dnf and brew still need it.

## 7. Hooks

- A hook runs after its tool's package and links. A tool can be only a hook.
- It receives `--dry-run`, `--verbose` and `--force`, and variables such as
  `DOTYARD_REPO`, `DOTYARD_PLATFORM`, `DOTYARD_COMMAND` and `PKG_MANAGER`.
  Hooks that still read the old `DOTFILES_*` names get those too, only while
  they run.
- It prints nothing when there is nothing to do. `next: …` lines go to Next
  steps.

For the new version:

- [x] General hooks ship with dotyard, so they are versioned and updated with it
- [ ] Document the interface and keep it stable
- [ ] Let a hook say which platforms it supports, so a tool shows up only
      where it can be installed
- [ ] Allow hooks in any language, not only `.sh`
- [x] Shared hooks: general ones ship with dotyard, such as the installers for
      aether, massCode, superfile, espanso and warp. Personal ones live in
      `~/.config/dotyard/hooks/`

## 8. Platforms and first run

| Platform | Package manager |
|---|---|
| Arch | pacman, plus yay for the AUR |
| Debian, Ubuntu | apt |
| Fedora | dnf |
| macOS | Homebrew |
| Windows | winget |

The distro comes from `/etc/os-release`, not from which commands exist.

Tools can also come from mise, npm, cargo and other language package managers.
The order is in [Manifest per tool](#manifest-per-tool).

**Linux and macOS:** `curl … | bash` checks for git, puts dotyard in
`~/.local/share/dotyard`, links `~/.local/bin/dotyard`, and restarts from that
copy. If `~/.local/bin` isn't on `PATH`, it prints the line to add. Then
`init` clones your dotfiles over HTTPS, because SSH keys don't exist yet.

**Windows:** `bootstrap.ps1` installs Git for Windows when needed, finds
`bash.exe`, and hands over to the same script.

Known problems to handle:

- Debian's `yq` package is a different program, so it is downloaded from
  GitHub with its checksum verified.
- A fresh Arch machine has no yay, so the AUR helper has to be built first.
- Git Bash's ssh can't use 1Password's agent on Windows. Git has to be told to
  use Windows' own OpenSSH.
- Some file systems, such as network shares, refuse symlinks.

## 9. Interactive setup

This is what Pavel wants most: **checkbox lists and a progress display for every
step.** Today's version has four steps: pick tools, pick which are required,
pick a theme, pick a login shell.

- [x] Checkboxes for every list, with the current choices already ticked
- [x] A progress bar for the whole run, and a clear state for each tool
- [x] Type to filter a long list, which `gum choose` couldn't do when checked
- [x] Plain numbered lists when the nicer screen isn't available
- [ ] Turn the theme step into something a dotfiles repo can add, since it is
      personal

## 10. New features

### Manifest per tool

Designed with Pavel on 2026-12-30. Manifests are part of dotyard, not of the
user's dotfiles repo. The user changes a location in `config.yml`.

```text
dotyard repo:   dotyard                  the script
                manifests/<tool>.yml     where a tool's config goes, its packages
                hooks/<tool>.sh          general extra steps
dotfiles repo:  config/<tool>/           configs, one folder per tool
user:           ~/.config/dotyard/       config.yml, personal hooks, and shared
                                         files that aren't a tool (shell, ...)
```

For each tool, the first of these that has an answer is used:

1. The user's `config.yml`.
2. dotyard's `manifests/<tool>.yml`.
3. The default: `config/<name>` links to `~/.config/<name>`, and the package has
   the folder's name. In today's manifest, 37 of the 54 tools already use only
   that kind of link.

- Every folder in the dotfiles repo's `config/` is a tool, unless it's archived.
- A manifest for a tool the user doesn't have does nothing.
- A manifest has the same fields as an entry today. It lists only what differs
  from the default.
- A destination outside `$HOME` is still a root-owned copy.
- Finding a tool doesn't install it. Each machine still picks its own in
  `config.yml`.
- Folders in `~/.config` that dotyard doesn't manage are listed, so they can be
  added. They are never taken over automatically, because they can hold app
  data and logins.
- `dotyard archive <tool>` moves the config folder to the archive. The manifest
  stays, since it belongs to dotyard.
- Folders that aren't tools can only move once the old `dotfiles` script is
  retired, or as copies, because it still reads `config/shell` and
  `config/theme`.

**Packages** are listed by package manager, not by platform: pacman, yay, paru,
apt, dnf, brew, winget, choco, scoop, mise, npm and cargo. This replaces the
`aur/` prefix. When several work on a machine, the system's own package manager
goes first, then yay or paru, mise, cargo and npm.

```yaml
package:
  pacman: fd
  apt: fd-find
  dnf: fd-find
  brew: fd
  winget: sharkdp.fd
```

**Hooks** are split the same way as manifests. General ones, such as the espanso
and superfile installers, ship with dotyard in `hooks/`. Personal ones, such as
`secureboot` and `omarchy`, are the user's, in `~/.config/dotyard/hooks/`.

Still open:

- Whether `config.yml` changes should follow the user to other machines. Today
  that file is per machine and never committed. Suggestion: keep it that way.
- When a tool has both a dotyard hook and a personal one: run both, or only the
  personal one.

### Install order

1. Critical: mise, yay, npm, go, gum
2. High: 1Password, git
3. Everything else, alphabetically

A tool with an `op://` file waits for 1Password automatically.

### Backup and restore

The 2026-10-25 reinstall took many hand-typed commands. The aim is: back up,
reinstall the system, run dotyard, done.

- `backup <drive>` copies a list kept in the dotfiles repo, per tool and per
  machine, keeping real paths and permissions. It includes root files, ignored
  files in the repo and database dumps. It writes checksums and a `RESTORE.md`,
  and refuses drives that can't hold permissions or symlinks.
- `restore <drive>` runs before linking, never overwrites newer files, and sets
  the right owner and permissions on system files.

### Packages with no config

33 hand-installed packages were lost in that reinstall. Bring back a plain
"install these" list, or a command that records what is installed and not
covered by a tool.

### Machine extras

- `services:` in `config.yml`, to enable things like sshd and Tailscale
- Adding you to the docker group only when that machine asks for it, because it
  is as powerful as root
- `doctor` warns about failed services that dotyard installed, and about
  ignored files that no backup covers

### Commands around the script

Shell completions for bash, zsh and fish, a man page, and documentation in
`docs/`.

## 11. Tests

- [ ] Containers in CI: Bash 3.2, Debian, Fedora, Arch
- [ ] Cases: a fresh machine, the move from `dotfiles.sh`, update, wipe, and
      config follow-up when a package is removed outside dotyard
- [ ] ShellCheck and `bash -n`
- [ ] A small dotfiles repo with three tools (git, starship, fd), no hooks and
      nothing of Pavel's. Whatever breaks shows what is still personal
- [ ] Real machines: `status` and `link -dv` say the same as `dotfiles` does
- [ ] macOS, and Windows through Git Bash

The old container tests in `~/Projects/playground` on omasurface are the
starting checklist. Tests use a fake home folder, never the real one. Rewriting
git history also happens in a separate clone, because live configs link into
the dotfiles repo.

## 12. Repo and releases

- `main` has two rulesets: signed commits with no bypass, and pull requests with
  linear history that the owner can bypass.
- Check on the first pull request which merge button works with signed commits.
  "Rebase and merge" may not.
- Commits follow the conventional format. `BREAKING CHANGE:` is used for any
  change to config keys, commands or the manifest.
- Finish the semantic-release-lab project first, then set up branches, release
  candidates and the changelog from what it shows. The first idea is
  `feat/*` → `dev` → `rc` → `main`.
- Changes are tested by Pavel before they are committed.

## 13. Packaging

**Our own packages first**, one manager per pull request:

| Format | How |
|---|---|
| Homebrew | A formula in `PaleBluDot/homebrew-tap` |
| AUR | A `PKGBUILD` |
| `.deb`, `.rpm` | Built with nfpm and attached to the release |
| Windows | Scoop bucket or winget manifest |

**Official repos later**, once it is stable and has users: Debian, Fedora, Arch
and Homebrew core. They need:

- a license, a man page, a changelog and tagged source archives
- no downloads during installation
- every dependency already packaged, which matters for `yq` and `gum`
- a sponsor or reviewer in each distro. Debian 14 was expected to freeze around
  early 2027, so it is likely too soon for that one

## 14. Steps

1. **Clean up `dotfiles.sh`** in the dotfiles repo
   - [ ] Move the [personal parts](#personal-parts-to-take-out-of-the-script)
         into hooks, and test with the current script
2. **Bring it into dotyard**
   - [ ] Copy the script and its git history, with as few changes as possible
   - [ ] Rename it, and separate its own folder from your dotfiles folder
   - [ ] Add `init`, `self-update` and the `version: 1` check
   - [ ] Write `docs/manifest.md` and an example manifest
3. **Test it** as described in [Tests](#11-tests)
4. **Switch over**
   - [ ] Use it for real on one laptop, then on the other machines
   - [ ] Replace `dotfiles.sh` with the small installer, and rewrite that README
   - [ ] Keep `dotfiles` working as a link to `dotyard` for a while
5. **Improve it**, with release candidates, up to v3.0.0
   - [ ] The setup screen first
   - [ ] Then the manifest per tool, install order and hook interface
   - [ ] Then backup and restore, and the other new features
6. **Package it**: our own packages, then the official repos

## 15. Still to decide

| Question | Options | Suggestion |
|---|---|---|
| Git history | Keep it with `git filter-repo`, or start fresh | Start fresh. Version numbers start over anyway, and the old history stays in the dotfiles repo |
| Version number | Continue from v2.31.x, or start at 1.0.0-alpha | Start at 1.0.0-alpha, since version numbers start over |
| Updates | One `update`, or `update` and `self-update` | Two |
| Reading YAML | Keep `yq`, or a simpler format Bash can read | Keep `yq`, since manifests stay YAML |
| Setup screen | Keep `gum`, or write our own | `gum` for the port, then test our own against it |
| Links and installs | Our own code, or build on stow, dotbot or mise | Our own. Stow doesn't fit the current folder layout |
| Releases in the dotfiles repo | Keep, or stop | Stop once the script has left |
| License | MIT or Apache-2.0 | MIT, before it goes public |

## 16. Dropped or later

- **Dropped:** TypeScript, Node and npm, `diff`, unattended setup, WSL
- **Later:** finding files that dotyard doesn't manage, `watch`

## 17. Work outside dotyard

### Dotfiles repo

The October review listed these fixes for your own configs. They have not been
checked against the current repo, except where noted.

- One environment file for zsh and bash. `~/.zshenv` is already linked from
  `shell/env`
- Shell functions that work in bash and zsh
- `.zshrc` checks that a tool exists before starting it
- Push over SSH while cloning over HTTPS. The `gh` credential helper is still in
  `config/git/gitconfig`, which that plan wanted removed
- glow and atuin from GitHub releases where a distro has no package
- `CODEX_HOME` for the ChatGPT desktop app on Linux
- Rebuild bat's theme cache after a fresh install, and install figlet's fonts
- Rotate the Pushover, Plex and Overseerr tokens that were once public, if that
  hasn't been done

### Separate plans

| Plan | State when last written | Archived file |
|---|---|---|
| Keep the `claude` SSH key out of the 1Password agent | Done on omasurface, open on other machines | `claude-key-agent-limit-original.md` |
| Lid-closed toggle in the Omarchy bar and menu | Dotfiles issue #159 is open and has a branch | `okay-i-need-a-cheeky-waterfall-of-ca7c07f3-8fcb-44a6-b71d-d632be07dfcf.md` |
| GPG signing keys on YubiKeys | Planned | `yubikey-gpg-plan.md` |
| pfSense VLANs and addresses | Applied as of December 2026 | `vlan-address-plan-original.md` |

## 18. Notes from the first review

Everything Pavel commented on pull request 1 (2026-12-30), to come back to.

| Comment | Where it stands |
|---|---|
| Will it work exactly like the current `dotfiles.sh`? | **To check.** Pavel tries it for real once it is merged |
| Claude does the work, Pavel directs it and does the system design | **Done**, in [Goal](#1-goal) |
| Maybe no manifest: one file that lists package names, and an install script per tool, loaded like hooks | **Designed.** One small manifest per tool instead, in [Manifest per tool](#manifest-per-tool) |
| Put a pin on the manifest fields for now | **Designed.** Goes with the point above |
| Make the command line more like atuin's | **Later**, once the merged version is checked. See [Commands](#5-commands) |
| Runs should show up in `journalctl`, so a server can send them to Graylog | **To build.** See [Output and logging](#output-and-logging) |
| 3.0 is changing and starts from scratch, with a proper way to do version control and "updating for actions" | **To design.** Version numbers start over |
| mise, npm, cargo and other language tools as package managers | **Designed.** Manifests list packages by package manager, in [Manifest per tool](#manifest-per-tool) |
| Answer the open questions right away | **Waiting for Pavel.** Suggestions are in [Still to decide](#15-still-to-decide) |
