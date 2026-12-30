# dotyard

dotyard is a dotfiles manager in Bash. It installs tools, links their configs
from the user's dotfiles repo, and undoes all of that again.

**The aim:** set up a new machine to your liking with one command, without
messing around. When a choice isn't clear, take the one with the fewest steps
and questions for the user.

## Read first

| Before you | Read |
|---|---|
| change code | `docs/development.md`: layout, names, comments, adding a file or command |
| change a manifest or `dotyard.conf` | `docs/manifest.md` |
| write or run tests | `docs/testing.md` |
| touch hooks, backups or logs | `docs/hooks.md`, `docs/backup.md`, `docs/logging.md` |
| release | `docs/releasing.md` |

`docs/plan.md` is the owner's plan. Change it only when the owner asks. When it
and this file disagree, this file is newer.

## Rules that are never broken

1. **Never lose a user's file.** Back it up or stop. Nothing tracked in their
   dotfiles repo is deleted or replaced without asking.
2. **Only remove what dotyard installed.** Its own record says what that is, and
   with which package manager. Everything else stays, with a message.
3. **`--dry-run` changes nothing** and never asks for sudo.
4. **Config files are text.** They are never sourced or evaluated. Check every
   value before it reaches a command, a path or sudo.
5. **A mistake in `dotyard.conf` stops the run** before anything changes.
6. **Secrets never show up** in a message, a log, a commit or a pull request.

## Code

- Keep it simple. Write the plain way, not the clever way. No layers, flags or
  options nobody asked for.
- Bash 3.2 is the oldest version: no associative arrays, `mapfile`, `local -n` or
  `${name,,}`.
- Names say what something is or does: `install_missing_package`, not `do_pkg`.
  No `tmp`, `data`, `misc` or `helpers`. This goes for tests and scripts too.
- Comment heavily and in plain words. Every file says what it is for. Every
  function says what it does, its arguments, what it prints or sets, and its exit
  codes. Say why wherever that isn't obvious.
- One function does one job. A list of things lives in one place.
- `if some_function` and `some_function || ...` make Bash ignore errors inside the
  function. Check each step that matters with `|| return 1`.

## Decisions about how dotyard works

The owner made these. Don't bring back the old way. Some aren't built yet: the
docs say what works today.

- **Settings** are plain `.conf` files with `[[section]]` headers, not YAML. A
  tool's name isn't repeated inside its own manifest.
- **Manifests** come with dotyard, one per tool. The user's `dotyard.conf` wins over
  the manifest, and the manifest wins over the default.
- **Hooks** are the user's own, in `~/.config/dotyard/hooks/`. dotyard ships none
  and doesn't ask before running one. It checks that nobody else can change it.
- **Packages** come from, in this order: the system's package manager, the maker's
  own apt or dnf repository, the maker's `.deb`, then mise for tools that are only on
  GitHub. dotyard has no GitHub downloader of its own.
- **Wayland or X11** is found out by dotyard. Only the manifest knows the
  difference. The user never sets it or reads about it.
- **`dotyard doctor` only shows** problems and changes nothing. `dotyard doctor fix`
  repairs what it can, and never guesses.
- **An error in `dotyard.conf`:** every command says there is one and to run
  `dotyard doctor`. Only doctor shows the details.
- **Help** is `-h` and `--help`. There is no `help` command.
- **Nothing personal** is built in: no names, hosts, repo addresses or themes of one
  user. dotyard only clones a repo that the user named.
- **The older `dotfiles` script** can be on the same machine. dotyard shares no file,
  folder, command or variable with it.

## Running and testing

- **Never run dotyard on the machine you work on**, not even with `--help` or
  `--dry-run`. It can write settings and a log. Use a container.
- One Debian container at a time, for a quick check of what you changed. Name it
  `dyt-` and your task, and start it with `--rm`.
- GitHub Actions runs the full suite on every pull request. Don't run it yourself.
- Remove only containers and images you made. Never use a Docker prune command.
- Install nothing on the machine itself.
- Say plainly what failed and what you didn't test.

## Git and pull requests

- `main` is what users get. Work goes into `dev`, in small pull requests that do one
  thing. Split big changes by area, so that nothing has to wait for them.
- Commit, push or open a pull request only when the owner asks, or when your task
  says so.
- **Never complete a pull request on your own.** Only the owner decides that, and
  only for the one they name. It is always a squash, never a merge commit.
- A pull request from `dev` into `main` is the owner's alone. Completing it
  publishes a release.
- Conventional Commits, in commits and pull request titles. Commits are signed.
- No Claude co-author, session link or "Generated with" line anywhere.
- No force-push, and no direct push to `main` or `dev`.
- Don't change repo settings, rulesets or visibility. Don't add a license, and don't
  publish packages, tags or releases.
- Don't put personal details, hostnames or IP addresses in files or pull requests.

## How a change gets into dev

1. **`builder`** builds it, fast, and opens the pull request.
2. **`reviewer`** leads the review. It calls the specialists the change needs:
   `security-reviewer`, `code-reviewer` and `experience-reviewer`. It writes one report. None of
   them changes anything.
3. **`refactorer`** fixes and simplifies from that report, on the same branch.
4. It is squashed into `dev`, once the checks pass.

The refactorer never runs without a report from the reviewer, and neither starts
while the pull request is still being built. The owner types `/finish-pr` and a
number to run steps 2 to 4.

A list of ways in which dotyard broke never goes straight to the builder. The reviewer
repeats and sorts them first, and the owner picks what is fixed. They start this with
`/fix-breaks`.

Reviews happen at two checkpoints:

- **Every pull request into `dev`:** `code-reviewer`, and `security-reviewer` when the change
  touches sudo, the user's files, downloads or someone else's repo. Harm is cheapest to fix
  here.
- **Before `dev` goes into `main`:** all three, for one area of the code at a time. The owner
  starts this with `/final-review`.

When simple to use and simple code don't agree, simple to use wins.

Subagents work in Claude Code's own worktrees, in `.claude/worktrees/`. Remove each
one when its work is pushed. Run at most four subagents at once. The specialists of a
review count too.

### Split the work so that nothing waits

A worktree keeps the files of two agents apart while they work. It doesn't help when both
change the same lines: then one pull request has to be fitted to the other. So plan first:

- **No two running tasks change the same file.** List the files of a new task, and compare
  them with every running task and open pull request, before you start it.
- **Give each agent its own files by name**, and the ones it may not touch.
- **Shared parts go first, alone.** When several tasks need the same new function, build that
  one, put it in `dev`, and then start the others side by side.
- **When two tasks need the same file**, make them one task, or run them one after the other.
- When every task has to change the same file, that file is the problem. Split it.
