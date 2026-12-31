# Hooks

A hook is a script of your own that installs a tool dotyard doesn't support, or
does extra steps for a tool. dotyard comes with no hooks.

**A hook runs with your rights: it can read, change and delete everything you can.
Never copy one that you haven't read.**

## Add a hook

Make the folder for your hooks:

```bash
mkdir -p ~/.config/dotyard/hooks
```

Put the hook in it and name it after the tool, such as `yt-dlp.sh`. This one is
complete:

```bash
#!/usr/bin/env bash
#
# Installs yt-dlp from its GitHub releases. It needs Python.
#
# platforms: linux mac
# dry-run: yes

set -euo pipefail

program="$HOME/.local/bin/yt-dlp"

# Already there: print nothing, so dotyard knows that nothing changed.
if [[ -x $program ]]; then
  exit 0
fi

if [[ " $* " == *" --dry-run "* ]]; then
  echo "dry run, would install yt-dlp in ~/.local/bin"
  exit 0
fi

mkdir -p "$HOME/.local/bin"
curl -fsSL -o "$program.download" https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp
chmod +x "$program.download"
mv "$program.download" "$program"
echo "yt-dlp: installed in ~/.local/bin"
```

Then make sure only you can change it, and run it:

```bash
chmod go-w ~/.config ~/.config/dotyard ~/.config/dotyard/hooks ~/.config/dotyard/hooks/yt-dlp.sh
dotyard link yt-dlp
```

After that it runs on every `dotyard link` and `dotyard update`, after the tool's
package and links. So check first, and do nothing when there is nothing to do.

A tool that only has a hook gets no package: dotyard doesn't look for one with its
name. That is a tool with no folder in `config/` of your dotfiles repo, no manifest in
dotyard, and no package in `dotyard.conf`. When you do want the package, name it there:

```ini
[[yt-dlp.package]]
apt = yt-dlp
```

- Any language works. A `.sh` file runs with `bash`. Any other file needs a `#!`
  line and `chmod +x`.
- Keep one hook per tool.
- Hooks from the old `dotfiles` script can be moved here. dotyard doesn't run them
  from the dotfiles repo.

## What dotyard checks before it runs one

- **You picked the tool.** You named it, chose it on the setup screen, or it is in
  `dotyard.conf`. dotyard never adds a tool with a hook to that file by itself.
  A tool that was already in there when you wrote its hook counts as picked, also
  when dotyard added it.
- **It is yours.** The file belongs to you, and nobody else can write to it, to its
  folder, to `~/.config/dotyard` or to `~/.config`. A group that can write counts
  too, also the one with your own name. On macOS an access list counts as well;
  `chmod -N` removes it.
- **It is a file, or a link to one.** A link to another link doesn't run. A hook
  that you keep in your dotfiles repo can need `chmod go-w` again after a pull.

On Windows you can't rely on the check of who can write: the permissions that
dotyard sees there aren't the real ones.

When a hook may not run, the tool fails and the message says why.
`dotyard doctor <tool>` checks a hook without running it.

## Run a hook after all tools

Put `# run: last` at the top of a hook that needs the other tools to be ready. It then
runs once, at the end of `dotyard link`, `add`, `update` and the setup screen, also when
you named only other tools. This one gives your configs their colours, with a script
`bin/theme-set` in your dotfiles repo:

```bash
#!/usr/bin/env bash
#
# Fills in my theme, with bin/theme-set from my dotfiles repo.
#
# run: last

set -euo pipefail

# --quiet: it prints only errors, so dotyard doesn't count every run as a change.
bash "$DOTYARD_REPO/bin/theme-set" --quiet my-theme
```

Save it as `~/.config/dotyard/hooks/theme-set.sh`, make it only yours as above, and pick
it once with `dotyard link theme-set`.

- More than one of these hooks run in the order of their names.
- It doesn't run when its own tool failed, or when you stop the run with Ctrl-C.
- When it fails, the tool counts as failed, but it stays in `dotyard.conf`.

## Programs in your git config

These aren't dotyard's hooks, but git runs them too. A gitconfig can name programs, and a
linked one can come from somebody else's dotfiles repo. So dotyard turns off what it
doesn't need when it calls git itself:

- **Always off:** git's own hooks (also the ones in `.git/hooks`), `core.fsmonitor`, the
  pager, checking signatures in `git log`, `core.alternateRefsCommand`,
  `rebase.instructionFormat`, addresses that start with `ext::`, git's tracing to a file (`trace2`), and cleaning up after a fetch,
  with its `gc.recentObjectsHook`. Your own git still cleans up.
- **Commands that only look**, such as `status`, `doctor`, `info` and `archive`, start no
  program from your git config. The one exception is a repo that you cloned with
  `--filter`: git can then get a missing file from the server, as described below.
- **What still runs** in `init`, `update` and a clone of a tool's plugin, because they don't
  work without it:
  - To reach the server: your login helper (`credential.helper`, `core.askPass`), SSH command
    (`core.sshCommand`), `core.gitProxy`, the `uploadpack` of a remote, and a
    `git-remote-...` program for an address such as `hg::...`. With `http.saveCookies` git
    also writes the server's cookies to the file in `http.cookieFile`.
  - When the address is a folder on this computer: `uploadpack.packObjectsHook`.
  - Filters such as git-crypt, and merge drivers.
  - To sign your commits: `gpg.program`, the program for another `gpg.format`, and
    `gpg.ssh.defaultKeyCommand`.

`update --dry-run` gets new commits too, so it can start the programs for reaching a server.

git 2.54 can also have hooks written in the config itself, and can't turn them all off at
once. There they still run during `init`, `update` and a clone. Newer versions can.

With git older than 2.31, `dotyard init owner/repo` can't turn anything but the tracing off
when you are logged in to gh, because gh starts git itself. Everything in your git config
then runs, also hooks.

When you call git yourself, everything in your git config runs as usual. So read a gitconfig
from somebody else before you link it.

## Lines at the top

All are comments in the first 30 lines, and you can leave them out. Other
languages use their own comment mark, such as `//`.

| Line | What it means |
|---|---|
| `# platforms: debian mac` | Only runs there: `arch`, `debian`, `fedora`, `linux`, `mac`, `windows` or `all`. Without it: `all` |
| `# dry-run: yes` | It changes nothing with `--dry-run`. Without it, a dry run only says that the hook would run |
| `# run: last` | Runs [after all tools](#run-a-hook-after-all-tools), not right after its own tool |

## What a hook gets

The arguments `--dry-run`, `--verbose` and `--force`, when you gave them to
dotyard, and these variables:

| Variable | Value |
|---|---|
| `DOTYARD_REPO` | Full path of the dotfiles repo |
| `DOTYARD_PLATFORM` | `arch`, `debian`, `fedora`, `mac` or `windows` |
| `DOTYARD_COMMAND` | `link`, `add`, `update` or `setup` |
| `DOTYARD_TOOL` | The tool's name |
| `PKG_MANAGER` | `pacman`, `apt`, `dnf`, `brew` or `winget` |

The old names `DOTFILES` (the repo), `DOTFILES_PLATFORM`, `DOTFILES_COMMAND` and
`DOTFILES_TOOL` work too. A hook can't read answers from standard input.

A hook doesn't get the 1Password session of dotyard or of your shell. A hook that uses
`op` has to sign in itself.

## What a hook gives back

| Output | What dotyard does |
|---|---|
| Nothing | Nothing changed |
| `next: <text>` | Lists the text at the end, for you to do by hand |
| Any other line | Shows it, and counts the tool as changed |

Any exit code but `0` means that the tool failed. The other tools still run.
