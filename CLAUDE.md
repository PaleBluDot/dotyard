# dotyard

dotyard is a dotfiles manager in Bash. It installs tools, links their configs
from the user's dotfiles repo, and undoes all of that again.

dotyard is for getting a system up and running quickly, and for managing dotfiles: test every
feature against that.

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
- Comment heavily, in plain words.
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
- **Themes** aren't part of dotyard. The script `theme-set` in the owner's dotfiles repo
  does them, through a hook of the user's own. Add nothing for themes.
- **`dotyard doctor` only shows** problems and changes nothing. `dotyard doctor fix`
  repairs what it can, and never guesses.
- **An error in `dotyard.conf`:** every command says there is one and to run
  `dotyard doctor`. Only doctor shows the details.
- **Help** is `-h` and `--help`. There is no `help` command.
- **Nothing personal** is built in: no names, hosts or repo addresses of one user.
  dotyard only clones a repo that the user named.
- **The older `dotfiles` script** can be on the same machine. dotyard shares no file,
  folder, command or variable with it.

## Running and testing

- **Never run dotyard on the machine you work on**, not even with `--help` or
  `--dry-run`. It can write settings and a log. Use a container.
- Each agent runs one Debian container at a time, for a quick check of what it
  changed. Name it `dyt-` and your task, and start it with `--rm`.
- Before you report a change, run shellcheck and the test files that use it. GitHub
  Actions only runs `lint` on a pull request into `dev`. All tests run on the one from
  `dev` into `main`, after every change that goes into `dev`: don't run them all yourself.
  Bash 3.2, Fedora, Arch and macOS are not tested: say so when your change could matter
  there.
- Remove only containers and images you made. Never use a Docker prune command.
- All agents share one scratchpad. Make your own folder in it with
  `mktemp -d -p <scratchpad>`, and delete nothing outside it.
- Install nothing on the machine itself.
- Say plainly what failed and what you didn't test.

## Git and pull requests

- `main` is what users get. Work goes into `dev`, in small pull requests that do one
  thing. Split big changes by area, so that nothing has to wait for them.
- For work the owner asked for, the lead commits, pushes and opens the pull request into `dev`
  without asking, and says plainly what isn't done. A subagent does so only when its task says
  so.
- **Never approve or complete a pull request on your own.** Only the owner decides
  that, and only for the one they name. It is always a squash, never a merge commit.
- A pull request from `dev` into `main` is the owner's alone. Completing it
  publishes a release.
- Conventional Commits, in commits and pull request titles. Commits are signed.
- Branches follow the same types: `feat/first-run`, `fix/system-files`, `docs/road-map`.
  Never `claude/...`, whatever name a session was given.
- No Claude co-author, session link or "Generated with" line anywhere.
- No force-push, and no direct push to `main` or `dev`.
- Don't change repo settings, rulesets or visibility. Don't add a license, and don't
  publish packages, tags or releases.
- Don't put personal details, hostnames or IP addresses in files or pull requests.

## How work is handed out

- **The project's coordinator plans the work, and is the only place that hands out tasks.**
  When you find other work, report it to the coordinator. Don't start it yourself.
- Each task gets its own thread, its own worktree in `.claude/worktrees/` and its own branch
  from `dev`. It makes one small pull request into `dev`, and ends when that is in `dev`.
- **No two threads change the same files.**
- A thread first reads this file on `dev`, the road map (`dotyard-roadmap.md` in the owner's
  docs vault) and the Dotyard board in Todoist. The owner's decisions are recorded there, not
  only in chat.
- The owner decides what users see. The lead asks them before any choice that they would
  notice. A subagent reports such a choice to the lead.
- Threads make the changes themselves, in the local files on the owner's computer. Work only
  goes to the owner's own dotyard session when a thread can't reach those files.
- Until v0.1.0 is out, only bugs that break a run are fixed. Everything else becomes a task
  in the section Next in Todoist.
- Keep this file up to date: a new or changed rule from the owner goes in it right away.

## How a change gets into dev

1. **`builder`** builds a small piece, fast, and tests it. It doesn't commit yet.
2. **`code-reviewer`** reads every change before it is committed, however small, also a
   fix. The lead, which is the main conversation of the thread, starts it. When it finds
   something, the builder or refactorer fixes that, and it reads the fix too. Only then is it
   committed and pushed, and the pull request opened if there is none. Only bringing `dev` in
   without conflicts needs no look.
3. **`reviewer`** only hands the pull request to the specialists it needs: `security-reviewer`,
   `code-reviewer` and `usability-reviewer`. It passes their answers on to the lead, with the
   paths of their reports. None of them changes anything.
4. **`refactorer`** gets those paths from the lead and reads the reports. It checks each
   finding in the code, then fixes and simplifies on the same branch. Each of its commits goes
   through step 2 first. The lead asks the owner first about a finding on how dotyard should
   work, and about a disagreement between specialists. When the refactorer reports one that it
   left alone, the lead asks the owner before the commit.
5. It is squashed into `dev`, once the checks pass. Then the full tests run on the pull
   request into `main`. When one fails, fixing it comes first.

The refactorer never runs without the reports of a review, and neither the reviewer nor the
refactorer starts while the pull request is still being built.

**Full reports go in files, so that the main conversation stays small.** Each specialist
saves its complete report in the shared scratchpad, in the folder that the lead or the
reviewer names. It answers in at most 15 lines: the result, the number of findings of each
weight, the path, and one line for each critical or high finding and each decision for the
owner. The reviewer passes those answers on, also in at most 15 lines. The builder and the
refactorer do the same with a long report. Pass on the path, not the text.

The owner starts `/finish-pr` (steps 3 to 5 for one pull request), `/final-review`
(everything, before `dev` goes into `main`) and `/fix-breaks` (sorts a list of breaks
and fixes what the owner picks).

**The final review only fixes bugs that cause trouble when dotyard runs.** Anything else that is
found but works as it is becomes a task for the next release. After a release, only critical
bugs get a hotfix.

When simple to use and simple code don't agree, simple to use wins.

Subagents work in Claude Code's own worktrees, in `.claude/worktrees/`. Remove each
one when its work is pushed. Run at most five subagents at once, and at
most four that build or refactor. **The fifth place is only for a review agent**:
`reviewer` or one of its specialists. Specialists count too, so start a `reviewer` only
when there is room for the whole review. Together with its specialists it takes two to
four places for a pull request or a list of breaks, and four for the final review. A
`code-reviewer` that looks before a commit goes first. An agent that has reported and
stopped takes no place.

**Start the title of every subagent with the name of its agent**, then the task, such as
"Builder: Fix the setup steps" or "Code reviewer: Check fonts and repos". Use the same names in
updates to the owner, so that they can see who does what.

**Never stop everything to wait for one job.** A running task, a review or a pull request
only holds back work that changes the same files. Everything else goes on.

- Each time a subagent starts or ends, look for free work in your own task, and start it
  until the places are full, or nothing is left that can start safely. A review of one pull
  request is no reason to leave the other places empty. Only the fifth place stays empty when
  there is nothing to review.
- Work smart, so that there are no merge conflicts: **no two running tasks change the same
  file.** Compare a new task with every running task and open pull request first, and give
  each agent its own files by name. Adding a line in another place of a plain list, such as
  `src/modules.list`, is fine.
- When a task needs a file that is taken, cut it differently: start with the part that has
  its own files, and add the rest when the file is free.
- When many tasks need the same file, split that file early, in small pieces by area.
  Work on other files goes on during that.
- Only wait when nothing else can start. Then say which task waits, and for which file.
