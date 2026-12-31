# Manifests

A manifest tells dotyard how to install one tool and where its config goes.
dotyard ships one per tool, in `manifests/<tool>.conf`, and only for tools where
the defaults are wrong. Your own settings and changes go in
[`dotyard.conf`](#your-own-settings-dotyardconf), in the same format.

## The defaults

A tool is a folder (or a single file) in your dotfiles repo's `config/`. Without
a manifest, dotyard:

- links `config/<name>` to `~/.config/<name>`
- installs a package called `<name>` with the system's own package manager
- looks for a command called `<name>` to see if it is installed

These names in `config/` are never tools: `dotfiles`, `dotyard`, `op`, `shell` and
`theme`. They hold files that tools share, or that belong to dotyard or the old
dotfiles script. The same goes for hidden files, and for names with anything else
than letters, numbers, `.`, `_` and `-` in them, or a `-` at the end. A hook or a
section in `dotyard.conf` doesn't change that.

A tool doesn't need a folder in `config/` when it has a section or a name in
`dotyard.conf`. Without the folder it has no default link.

For each field, the first of these that has it is used:

1. your `~/.config/dotyard/dotyard.conf`
2. dotyard's `manifests/<tool>.conf`
3. the default

## Tools you no longer use

`dotyard archive <tool>` removes the tool's links and moves `config/<tool>` to
`archive/<tool>` in your dotfiles repo. What is in `archive/` isn't a tool. To
bring one back, move it to `config/` again and run `dotyard link <tool>`.
Sections for it in `dotyard.conf`, such as `[[fd.link]]`, stay and count again
then.

## Example

`manifests/fd.conf`:

```ini
# fd, a simpler find.

[[package]]
pacman = fd
apt = fd-find
dnf = fd-find
brew = fd
winget = sharkdp.fd

[[command]]
apt = fdfind

[[link]]
ignore = ~/.config/fd/ignore
```

The tool's name isn't in the file, because the file name says it.

## The format

| Line | Means |
|---|---|
| `[[section]]` | The lines after it belong to this section |
| `key = value` | One value. The first ` = ` splits the line, with a space on both sides |
| `# text` | A comment, on a line of its own |
| Empty | Nothing |

- Any other line is a mistake. So is an unknown section or key, or the same key
  twice in a section.
- A value needs no quotes. It can have spaces, `=` and `#` in it, so a comment
  can't come after a value.
- Several values, such as packages or platforms, have spaces between them.
- Spaces around a key or a value don't count.
- dotyard reads the file as text and never runs anything in it. Only `~` and
  `$HOME` at the start of a path are filled in.
- A key can't have ` = ` in it, or start with `#` or `[`.

## Fields

| Section | Lines | Without it |
|---|---|---|
| `[[tool]]` | `platforms`: the only platforms the tool is for | Every platform |
| | `priority = high`: installed before the other tools | Normal order |
| | `gui = true`: skipped on a machine with no graphical session | Used everywhere |
| | `command`: the command that shows it is installed | The tool's name |
| `[[command]]` | Package manager = command, when it isn't the same everywhere | The tool's name |
| `[[package]]` | Package manager = what to install | The tool's name, with the system's package manager |
| `[[link]]` | Path in the tool's folder = destination | The whole folder, to `~/.config/<name>` |
| `[[link.<platform>]]` | The same, for one platform | |
| `[[clone]]` | Git repo = destination | Nothing to clone |

### package

| Platform | Package managers, in the order they are tried |
|---|---|
| `arch` | `pacman`, `yay`, `paru` |
| `debian` (and Ubuntu) | `apt` |
| `fedora` | `dnf` |
| `mac` | `brew` |
| `windows` | `winget`, `choco`, `scoop` |
| Every platform, after the ones above | `mise`, `cargo`, `npm` |

**With `[[package]]`, only the package managers it lists can install the tool.**
There is no fallback to the tool's name. A tool with only `brew` is not
available on Debian, unless [a hook of your own](hooks.md) installs it. Without
`[[package]]`, the tool's name is used with the system's package manager (the first
one in each row).

The value is one of these:

```ini
[[package]]
apt = glow
pacman = 1password 1password-cli
brew = -
```

- `glow` is one package. `1password 1password-cli` are two, installed together.
- `-` means it is part of the OS: dotyard only checks the command.
- A name can't start or end with `-`, and can only have letters, digits and
  `@ / . _ + : -` in it. Only `brew`, `scoop`, `npm` and `mise` take names with a `/`
  or an `@`, such as `my-tap/tools/fd` and `python@3.12`. For the others that would
  be a path, a group or a version. Only `mise` takes a web address, and options after
  a name: `github:owner/repo[bin=name]`.
- For `npm`, it is `name` or `@scope/name`, with or without `@version`, such as
  `cspell@8.1.0`. A folder, a file, a git address or a tag such as `@latest` is a
  mistake.
- Entries are alternatives. Only the first one that works on the machine is used.
- dotyard remembers each package it installs, and with which package manager, in
  `~/.local/state/dotyard/package-managers`. `unlink` and `wipe` remove only those.
  A package that you installed yourself stays. So does one from before dotyard
  remembered them: remove it with the package manager. A package that another installed
  package needs stays too, until nothing needs it. When dotyard is killed or the power
  goes out during an install, it doesn't remember those packages, so they stay as well.
- `npm` packages go in `~/.local`, so they don't need root. `mise` adds the tool to
  its global config.
- `npm` and `cargo` packages can run their own code while they install, as you. Only
  list packages you trust.
- AUR packages go under `yay` or `paru`. Both also install normal pacman
  packages, so a list that mixes the two goes there as well.
- A package comes from the AUR only with a `yay` or `paru` line, also when it has the
  tool's own name. When a `pacman` package isn't in the machine's repos, that line is
  used. Without one, installing stops with an error: anybody can put a package in the
  AUR under a free name.
- An empty `[[package]]` section means no package manager has it: only
  [a hook of your own](hooks.md) can install it.

### command

The same everywhere:

```ini
[[tool]]
command = spf
```

Or only different with some package managers. The others use the tool's name:

```ini
[[command]]
apt = batcat
```

Use one of the two, not both.

### link

The key is a path in `config/<tool>/`:

| Key | Means |
|---|---|
| `folder` | The whole folder (or the file, when the tool is a single file) |
| `config.yml` | `config/<tool>/config.yml` |
| `../shell/profile` | `config/shell/profile`, in another folder of `config/` |

`folder` is a reserved word. A file or folder in the tool's folder that is itself
called `folder` can't be linked on its own.

`../` is allowed only once, at the start.

The value is the destination. It starts with `~/` or `$HOME/`, or is a full path. It
can't have `..`, `.` or `//` in it or a `/` at the end, and can't be your home folder
or `~/.config` itself. The same goes for the destination of a `[[clone]]`.

`[[link]]` is for every platform. `[[link.<platform>]]` is for one: `arch`,
`debian`, `fedora`, `mac`, `windows`, or `linux` for all three Linux ones.

```ini
[[link]]
folder = ~/.config/example
../shell/profile = ~/.profile

[[link.linux]]
env = ~/.config/go/env

[[link.mac]]
env = ~/Library/Application Support/go/env
```

- When the same key is in more than one of them, `arch` wins over `linux`, and
  `linux` wins over `[[link]]`.
- A key that is only in sections for other platforms gets no link.
- `[[link]]` and `[[link.<platform>]]` replace the default link. Add `folder` to
  keep it.
- An empty `[[link]]` section links nothing.
- A path your repo doesn't have is skipped, because a manifest can't know which
  files you keep.
- A destination outside the home folder becomes a copy owned by root.
- Run `dotyard unlink <tool>` before you change or remove a link in `dotyard.conf`, and
  `dotyard link <tool>` after it. dotyard only knows the links as they are now, so it
  would leave the old link and its backup behind.
- A file with `secret://` or `op://` references is filled in from your password manager,
  but only when it is linked by itself, such as `config = ~/.ssh/config`. In a folder that
  is linked as a whole, which is the default, nothing is filled in: for references inside
  `{{ }}`, `link` warns and `doctor` shows it as a problem. See [passwords.md](passwords.md#link-the-file-by-itself).
- When your repo has `config/<tool>` but none of the paths in `[[link]]`, nothing is linked.
  `link` and `doctor` then warn, and name the paths that they looked for.

### clone

```ini
[[clone]]
ohmyzsh/ohmyzsh = ~/.config/zsh/oh-my-zsh
https://example.com/repo.git = ~/example
```

`owner/repo` is on GitHub. Anything else needs its full address.

`dotyard unlink` removes these clones. One with something of yours in it stays: another git
repo, a file you added or changed, or a commit that isn't on the server. `unlink` says so
and removes the rest of the tool.

### platforms

`manifests/tmux.conf`. tmux has the same package name everywhere, but doesn't run
on Windows:

```ini
[[tool]]
platforms = linux mac
```

Use it when the package name is the default. A tool that needs `[[package]]` is
already limited by the package managers it lists.

A tool is available on a platform when `platforms` allows it (or isn't there),
and a package manager or your own hook covers it.

## Your own settings: dotyard.conf

`~/.config/dotyard/dotyard.conf` says what this machine uses. It is never in your
dotfiles repo. A complete example:

```ini
# This machine's dotyard setup.

[[settings]]
shell = zsh
log_file = ~/.local/state/dotyard/dotyard.log
backup_suffix = .bak

[[packages]]
# Packages without a config.
pacman = htop jq
brew = htop jq

[[fonts]]
nerd = FiraCode JetBrainsMono Monaspace

[[repos]]
owner/website = ~/code/website

[[required]]
# unlink and the setup screen never remove these.
git
zsh

[[tools]]
# The other tools used here.
bat
espanso
fd
my-own-tool

[[espanso.link]]
folder = ~/somewhere/else

[[fd.package]]
brew = my-tap/fd

[[my-own-tool.package]]
brew = my-tap/tools/my-own-tool
```

Every section can be left out.

After you change `backup_suffix`, dotyard doesn't put older backups back. `unlink` and
`wipe` only name the ones that end in `.bak`, and leave them where they are.

| Section | Lines |
|---|---|
| `[[settings]]` | `shell`: the login shell, `zsh`, `bash` or `fish` |
| | `log_file`: where the log goes |
| | `backup_suffix`: the ending of backups, normally `.bak` |
| | `check_for_updates`: `false` to never hear about a new dotyard, or `true` |
| | `repo`: the folder of your dotfiles repo. `dotyard init` fills it in |
| | `password_manager`: where [secrets in config files](passwords.md) come from, `1password` or `none` |
| | `keep_password_session`: `true` to stay signed in until shutdown, normally `false` |
| `[[packages]]` | Package manager = the packages to install that [aren't a tool](#packages-with-no-config) |
| `[[fonts]]` | `nerd`: the [fonts to install](#fonts), with icons |
| `[[repos]]` | Git repo = destination: [your own repos](#your-own-repos) to clone |
| `[[required]]` | One tool name on each line. `unlink`, `remove` and `archive` only take these with `--force` |
| `[[tools]]` | One tool name on each line: the other tools used here |
| `[[<tool>.<section>]]` | Any section of a manifest, for one tool |

dotyard doesn't do themes. A `theme` line from an older version does nothing, and you
can remove it. To run your own theme script, use a [hook](hooks.md#run-a-hook-after-all-tools).

Only `[[required]]` and `[[tools]]` take names without ` = `, and they take
nothing else.

### Packages with no config

`[[packages]]` is for packages you want on this machine that have no config in your
dotfiles repo. It has one line for each package manager, with spaces between the
packages:

```ini
[[packages]]
pacman = htop jq
yay = some-aur-package
```

- `dotyard link` without a tool installs the missing ones, after the tools. With
  `-d` it only shows them.
- The package managers are the ones [for this platform](#package), without `mise`.
  Lines for one that this machine doesn't have are skipped. For one that is there but
  can't be used, such as `brew` on Linux, dotyard warns and skips the line.
- A `mise` line is a mistake: mise writes its list in its own config, and other
  machines can share that file.
- `dotyard unlink` and `dotyard wipe` never remove them. A package you take off the
  list stays installed.
- The names follow the same rules as [in a manifest](#package). A `-` instead of a
  name is a mistake here.

`dotyard doctor` lists the packages you installed by hand that belong to no tool or
font and aren't here yet, with the line to add. It never adds them itself. On Debian and
Ubuntu, it leaves out the basic system, kernels, metapackages, the boot loader and
packages that another installed package depends on or recommends.

### Fonts

```ini
[[fonts]]
nerd = FiraCode JetBrainsMono Monaspace
```

These are fonts with the icons of [Nerd Fonts](https://www.nerdfonts.com/) in them, for
your terminal and prompt. `dotyard setup`, `dotyard update` and `dotyard link` without
a tool install the missing ones, and so does `dotyard doctor fix`. Use the names of the
files in [its releases](https://github.com/ryanoasis/nerd-fonts/releases/latest), without
`.tar.xz`. For a name that doesn't exist, `dotyard doctor` shows the closest ones.

- On Arch and macOS, the fonts are packages: `ttf-firacode-nerd` with pacman and
  `font-fira-code-nerd-font` with Homebrew. The package manager also updates them.
- Debian, Ubuntu and Fedora have no packages for them. There, dotyard downloads the
  newest release, checks its SHA-256 and puts the font in
  `~/.local/share/fonts/dotyard/<name>/`. It isn't updated after that. For a newer
  version, delete that folder. dotyard then downloads the font again.
- A font that is there already, installed in any way, isn't installed again.
- When your fonts folder is in your dotfiles repo, dotyard writes and removes nothing
  there, unless git ignores `dotyard/` in it.
- A machine without a desktop gets no fonts. Neither does Windows.
- Take a name off the list to remove the font. The next `dotyard update`, or `dotyard link`
  without a tool, removes it when dotyard installed it. For the last font, take out the
  `nerd` line and keep `[[fonts]]`: without that section, no font is removed. A font that
  you switch off in `dotyard setup` is always removed when dotyard installed it.
- When `dotyard.conf` is gone, dotyard writes a new one with the fonts that it installed.
- `dotyard wipe` removes every font that dotyard installed.

In the settings of a program you need the font's own name, which can be another one:
`fc-list : family` lists them.

| In `dotyard.conf` | In programs |
|---|---|
| `FiraCode` | `FiraCode Nerd Font` |
| `JetBrainsMono` | `JetBrainsMono Nerd Font` |
| `Monaspace` on Arch and macOS | `Monaspace Neon NF`, and `Argon`, `Krypton`, `Radon` and `Xenon` |
| `Monaspace` on Debian, Ubuntu and Fedora | `MonaspiceNe Nerd Font`, and `Ar`, `Kr`, `Rn` and `Xe` |

Monaspace has two names because its makers put the icons in themselves. Arch and
Homebrew have a package of that. Nerd Fonts has to give its own version another name.

### Your own repos

```ini
[[repos]]
owner/website = ~/code/website
git@example.com:owner/notes.git = ~/notes
```

The lines are the same as in the [`[[clone]]`](#clone) of a manifest, and any git address
works. `dotyard setup`, `dotyard update`, `dotyard doctor fix` and `dotyard link` without
a tool clone each repo that isn't there yet, with all its commits.

- `owner/repo` is on GitHub. For a private one, log in with `gh auth login` first. Other
  addresses use the login that git or SSH has. git doesn't ask for a password, and an
  address with one in it is a mistake. SSH can still ask for the passphrase of your key,
  or whether you trust a server it doesn't know.
- A folder that is there is never changed, moved, pulled or deleted. When it is
  something else than the repo, dotyard names it and goes on.
- It counts as the repo when one of its remotes has the same owner and name.
- When one can't be cloned, the others still are. Only when a server can't be reached,
  dotyard doesn't try the ones after it: without a network, each one can take minutes.
- When cloning was stopped halfway, for example by a power cut, dotyard names the folder.
  Delete it and run `dotyard link` again.
- Each repo needs a folder of its own.
- `dotyard unlink` and `dotyard wipe` never delete these repos. A line you take out
  leaves the folder where it is.

### Change a manifest

Put the tool's name in front of the section, such as `[[espanso.link]]`,
`[[espanso.link.mac]]` or `[[espanso.tool]]`. The lines are the same as in a
manifest.

What you write replaces that whole field of the manifest, and the other fields
stay:

- `package`, `link` and `clone` are one field each. `[[espanso.link]]` also
  replaces every `[[link.<platform>]]` of the manifest, so write all the links you
  want.
- Each line of `[[tool]]` is a field of its own.
- `command` is one field, in `[[tool]]` and `[[command]]` together.

A tool's name can have dots in it. dotyard takes the section off the end, and
the rest is the name: `[[chromium-flags.conf.link.mac]]` is the `link.mac` section
of `chromium-flags.conf`.

### The first one

When there is no `dotyard.conf`, the first command that changes something writes
one. The tools and settings come from the first of these that is there:

1. `~/.config/dotyard/config.yml`, from an older dotyard
2. `~/.config/dotfiles/config.yml`, from the old dotfiles script. Its `log_file`
   is left out

Without one of them, choose your tools on the setup screen or with
`dotyard link <tool>`. dotyard never takes a list of tools or settings from your
dotfiles repo.

The old file is only read, and stays where it is. dotyard names the lines, settings
and tools it couldn't use.

### When there is a mistake in it

Every command that uses the settings stops before it changes anything, and says to
run `dotyard doctor`. A mistake is, for example, an unknown section or a wrong
destination. doctor shows all mistakes at once: the line, what is wrong and what you
can write there. It also shows a `repo` folder that isn't there and names that a tool
can't have. `dotyard config set` refuses a value that would be a mistake.

`dotyard backup` and `dotyard restore` only warn and go on. They stop when no `repo`
setting can be read either and `DOTYARD_REPO` isn't set.

### What dotyard writes in it

`dotyard add` moves a config folder into your repo. It writes a
`[[<tool>.package]]` or `[[<tool>.link]]` section only when the manifest and the
defaults don't fit: another package is installed, it comes from the AUR and has no
`yay` or `paru` line yet, the manifest doesn't link the whole folder, or dotyard
can't find a package for the tool at all. In that last case it writes `-`, so that a
later `link` doesn't try to install a guess.

`add` never deletes anything of yours:

- Your config is always kept as `.bak`, also with `--force`. An older `.bak` stops it.
- `--force` replaces a copy that your repo has already. The older one is moved out of
  your repo to `~/.config/<tool>.repo.bak`, with everything in it. Only you can read
  it, because it can hold secrets that git ignores. An older `.repo.bak` stops `add`.
  Delete it when you don't need it any more.
- A config with links into your dotfiles repo is refused. Run `dotyard unlink <tool>`
  first.
- When it can't write `dotyard.conf`, your config is linked and it shows the lines to
  add.
- An `add` that was killed can leave an unfinished copy in your repo,
  `config/.<tool>.dotyard-new`. The next `add` names it and stops.

`dotyard remove` takes that link section out again. Any other link section is yours
and stays. A package section always stays, because it can be yours too: `remove` names
it, so that you can delete it. As long as it is there, dotyard knows the tool.

dotyard rewrites the names in `[[required]]` and `[[tools]]`, in alphabetical
order. When you pick a login shell on the setup screen, it also changes
`shell`. `dotyard init` changes `repo`, and `dotyard config set` changes the
setting you name. Every other line is yours and stays as it is. Comments directly under
`[[required]]` or `[[tools]]` stay above the names. Other comments in those two
sections end up below them.

## Read the files in a script

`src/config/read-conf-file.sh` reads both kinds of file. In `dotyard.conf` it can
also change one value or one list of names, or remove a section, without touching
the other lines. It changes nothing in a file with a mistake in it. The comments in
it explain how to use it. What each section can have in it is in
`src/config/sections/`.

## Check the files

```bash
scripts/check-manifests
```

It needs only Bash. It reports lines, sections, keys, package managers and
platforms that it doesn't know, wrong values, and fields that only repeat a
default.
