# Working on dotyard

dotyard is written as small files in `src/`. A release is one file, made by
combining them.

## Layout

| Path | What it holds |
|---|---|
| `src/core/` | What every other file uses: settings, logging, paths, running commands. |
| `src/config/` | The manifests and dotyard.conf, and the reader of `.conf` files. |
| `src/config/sections/` | What each `[[section]]` of those files may contain. |
| `src/packages/` | Installing and removing packages. |
| `src/link/` | Linking configs, and setting up one tool. |
| `src/passwords/` | Getting secrets from a password manager. `password-manager.sh` says how to add one. |
| `src/setup/` | Setting up dotyard itself, git signing and SSH keys. |
| `src/backup/` | Backing up and restoring files. |
| `src/ui/` | What the user sees and answers. |
| `src/commands/` | The commands. A long one has more than one file. |
| `src/main.sh` | Reads the command line and runs the command |
| `src/modules.list` | Every file in `src/`, in the order they are loaded |
| `dotyard` | The launcher: runs dotyard from a clone, without building |
| `install` | Installs dotyard on Linux and macOS: downloads the repo and links the command. The README has the command for it |
| `bootstrap.ps1` | Installs dotyard on Windows. Released as it is, not built |
| `scripts/build` | Combines `src/` into `dist/dotyard`. Not part of a release |
| `scripts/build-man-and-completions` | Writes the man page and completions for a release |
| `scripts/build-test-file` | Makes `dist/test-dev`, one file to test `dev` with on a real computer. See [Test dev on a real computer](test-dev.md) |
| `scripts/test-dev` | The script part of that file |

Every file starts with a comment on what it is for. See
[Names and comments](#names-and-comments).

## Run your changes

`./dotyard` in the clone loads `src/` directly, so there is nothing to build.
It does real work on your machine: it writes a config and a log, and `link`
installs tools. Use a container to try things. Even `--dry-run` still writes
the log.

When a command fails, the error says where. From a clone that is the file and the
line, such as `src/link/clone-repos.sh line 42`. In the combined file it is only
the line in that file, where a `# ════ src/... ════` line shows which file the code
came from.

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
   comment at the top saying what it is for. Keep it under about 300 lines.
2. Add its path to `src/modules.list`. Functions can be used before the file
   that has them, but a variable that is read while loading has to be set in an
   earlier file.
3. Run `scripts/build`.

In `src/`, use `SELF_FILE` for the file the user started. `BASH_SOURCE` names
the `src/` file when dotyard runs from a clone.

## Add a command

1. Write `cmd_<name>` in `src/commands/<name>.sh` and add it to `modules.list`.
   A `-` in the name becomes `_` in every function name.
2. In `src/core/command-table.sh`, add a line for it: its group, arguments,
   flags and a summary. The help, the completions, the man page and the check
   whether a command exists all read that table. If the command only prints, add
   it to `command_only_prints` in `src/main.sh` too: then it writes no log or settings.
3. In `src/commands/help-texts.sh`, add `show_help_for_<name>`.
4. In `src/main.sh`, check that what `prepare_command` does first, such as
   reading the settings, fits the command.

The groups are Getting started (init, setup and config),
Tools, Maintenance and About dotyard.

A new flag goes in `print_flag_table`, in the same file, and in
`read_command_line`, in `src/core/command-line.sh`.

## Add a section or a setting

The steps are in the comments at the top of these files, next to the lists they change:

- a `[[section]]` of dotyard.conf or a manifest: `src/config/read-conf-file.sh`
- a setting in `[[settings]]`: `src/config/sections/settings.sh`

A new section uses `key = value` lines. The names in a list such as `[[tools]]` are read
as tools.

## Add a setup step

1. Write one file in `src/ui/`, with functions for the question, its lines in the summary
   and its work, and add it to `src/modules.list`. `src/ui/setup-fonts.sh` is an example.
2. Call the question in `ask_setup_questions` and the work in `show_setup_screen`, both in
   `src/ui/setup-screen.sh`.
3. Call the lines of the summary in `show_setup_plan`, in `src/ui/setup-plan.sh`. It stops
   when there is nothing to do, so add what your step does to that check too.
4. Add a test to `tests/command-line/setup-steps.bats`.

Nothing may change before the user says yes to the summary.

## Add a check to doctor

1. Write `check_<what>` in the `src/commands/doctor-...sh` file that fits. It only looks:
   `dotyard doctor` promises to change nothing. Report each problem with
   `report_failed_check`, and say in the message what the user has to do.
2. When there is only one right answer, write `repair_<what>` next to it, and report the
   problem with `report_repairable_problem` instead. That names the function, and
   `dotyard doctor fix` runs it. Repair with the functions that `link` and `setup` use,
   so that the same rules hold for backups. After the repairs all checks run again, so a
   problem only counts as repaired when it is gone.
3. Add the check to `DOCTOR_CHECKS`, and to `DOCTOR_CHECKS_FOR_ONE_TOOL` when it is about
   one tool, in `src/commands/doctor.sh`.
4. When the repair can need root, add it to `repair_needs_root` in
   `src/commands/doctor-fix.sh`, so that sudo asks for the password once.
5. Add a test to `tests/command-line/doctor.bats`, or to the file about that part.

## Use the files that ship with dotyard

`print_shipped_files_folder` prints the folder that has `manifests/`, for a clone,
a release and a package. When it isn't there, it prints an error and returns 1, so
only call it when a command needs it.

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
- Call git with `safe_git`, in `src/core/safe-git.sh`. It runs no hooks or other programs
  that a linked git config names. `safe_gh` does the same for gh. For only reading,
  don't use `git diff` or `git status`: they run filters.
- Keep it simple. Write the plain way, not the short or clever way.
- Messages from `log` also go to the system's journal, which others may read. Never
  put a secret or the output of `op` in one. See [Where dotyard logs](logging.md).
- `if some_function` and `some_function || ...` make Bash ignore failed commands
  inside that function. Check each step in it that matters with `|| return 1`.

## Names and comments

**Names** say what something is or does, without looking anything up:
`install_missing_package`, not `do_pkg`. That goes for files, functions, variables
and loop counters. Avoid words that fit everything, such as `data`, `tmp`, `misc`
and `helpers`.

| Kind | How | Example |
|---|---|---|
| Function that does something | A verb first | `remove_tool_clones` |
| Prints its answer | `print_`, or `list_` for one per line | `print_tool_package`, `list_tool_links` |
| Puts its answer in a variable | `set_`. The variable has the same name in capitals | `set_link_state` sets `LINK_STATE` |
| Answers yes or no with its exit code | Reads as a statement | `tool_is_installed` |
| Stops the run when something is missing | `require_` | `require_manifest` |
| Command | `cmd_` and the name of the command | `cmd_link` |
| Variable shared between functions | Capitals | `SELECTED_TOOLS` |
| Variable inside one function | Small letters, always `local` | `destination_path` |

`$(print_...)` starts a new process, which is slow in a loop over every tool. That
is what the `set_` functions are for.

**Functions** do one job. Split one that needs headings to follow it.

**Comments** are short, true and in plain words:

- Every file starts with what it is for.
- Every function has a comment that says what it does, its arguments, what it
  prints or sets, and its exit codes when they mean something.
- Every shared variable has a comment where it is first set.
- Say why, at every step where that isn't obvious.
- Change the comment together with the code. Don't refer to issue numbers or old
  plans.

```bash
# Clones a repo when it isn't there yet. A clone that is there is never changed.
#   $1: the tool
#   $2: the URL of the repo
#   $3: the destination, a path in the home folder
# Exit code: 1 when the clone isn't there afterwards.
clone_repo() {
```
