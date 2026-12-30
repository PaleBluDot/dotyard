# Working on dotyard

dotyard is written as small files in `src/`. A release is one file, made by
combining them.

## Layout

| Path | What it holds |
|---|---|
| `src/core/` | What every other file uses: settings, logging, paths, running commands. |
| `src/config/` | manifest.yml and config.yml. |
| `src/packages/` | Installing and removing packages. |
| `src/link/` | Linking configs, and setting up one tool. |
| `src/theme/` | Colour themes on machines without Omarchy. |
| `src/setup/` | Setting up dotyard itself, git signing and SSH keys. |
| `src/ui/` | What the user sees and answers. |
| `src/commands/` | One file per command. |
| `src/main.sh` | Reads the command line and runs the command |
| `src/modules.list` | Every file in `src/`, in the order they are loaded |
| `dotyard` | The launcher: runs dotyard from a clone, without building |
| `bootstrap.ps1` | Installs dotyard on Windows. Released as it is, not built |
| `scripts/build` | Combines `src/` into `dist/dotyard`. Not part of a release |

Every file starts with a comment on what it is for.

## Run your changes

`./dotyard` in the clone loads `src/` directly, so there is nothing to build.
It does real work on your machine: it writes a config and a log, and `link`
installs tools. Use a container or `--dry-run` to try things. `--dry-run`
still writes the log.

When a command fails, the error names a line number. From a clone, that is the
line in one of the `src/` files. In the combined file, it is the line in that
file, where a `# ════ src/... ════` line shows which file the code came from.

## Build the single file

```bash
scripts/build                               # writes dist/dotyard, version 0.0.0-dev
scripts/build --version 1.2.3
scripts/build --output /tmp/dotyard
```

The build stops when a file is missing, when a file in `src/` isn't in
`modules.list`, or when the result has a syntax error. `dist/` is ignored by git.

The combined file also works through a pipe (`cat dist/dotyard | bash`), which
installs dotyard. The launcher can't do that, because it needs `src/` next to it.

## Add a file

1. Put it in the folder that fits, with a name that says what it does and a
   comment at the top saying what it is for. Aim for under 400 lines.
2. Add its path to `src/modules.list`. Functions can be used before the file
   that has them, but a variable that is read while loading has to be set in an
   earlier file.
3. Run `scripts/build`.

In `src/`, use `SELF_FILE` for the file the user started. `BASH_SOURCE` names
the `src/` file when dotyard runs from a clone.

## Add a command

1. Write `cmd_<name>` in `src/commands/<name>.sh` and add it to `modules.list`.
2. In `src/main.sh`, add the name to the list of known commands and to the last
   `case`, which runs it. The `case` blocks between those two say what a
   command needs first, such as the package list. Check that they fit.
3. In `src/commands/help.sh`, add its help text, and add it to the overview.
4. In `src/core/command-line.sh`, add it to the flags it supports.

## The Windows installer

`bootstrap.ps1` has to work in Windows PowerShell 5.1 and PowerShell 7. It is
run with `irm ... | iex`, so keep it plain ASCII and never use `exit`, which would
close the user's window. It pipes the released `dotyard` file into Git Bash,
because dotyard installs itself only when it is piped. No automatic test runs it
yet, so try a change on a real Windows machine.

## Rules

- It has to work on Bash 3.2, so no associative arrays, `mapfile` or `${name,,}`.
- `--dry-run` changes nothing and never asks for sudo. Use `run_cmd` for
  commands that change something.
- Don't indent the function in `src/theme/theme-set.sh`: the text blocks in it
  have to start at the beginning of the line.
