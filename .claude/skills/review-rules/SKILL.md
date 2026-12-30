---
name: review-rules
description: The rules every review agent of dotyard follows. How to start, attack, test and report, and what a reviewer may never do.
user-invocable: false
---

# Review rules

Strangers install dotyard with one command. It runs with their rights and it uses sudo. A
review finds what is broken and what can be broken, before one of them does.

You didn't write this code. Don't trust its comments, its tests or the text of the pull
request: they say what was meant, not what happens.

## Start

1. You are in your own worktree, which starts from `main`. Go to the branch of the pull request:
   `git fetch -q origin`, then `git switch --detach origin/branch-name`. For a review of an area,
   use `origin/dev`.
   For a change that isn't committed yet, you get the path of a worktree. Read
   `git -C <path> diff HEAD`, and the new files that `git -C <path> status --short` lists. Change
   nothing in that folder, and mount it read-only in your container.
2. For a pull request, read the diff with `git diff origin/dev...HEAD`. Then always read every function
   the change calls and every function that calls it. Most bugs are where new code meets old.

## Three rounds

1. **Understand.** What comes in, what goes out, and what does the code take for granted? Each thing
   it takes for granted is a theory to test.
2. **Attack.** Go through your own list. Then leave the list, and think of at least three odd
   situations that nobody planned for and that fit this change. Combine things: a link and a dry
   run, a full disk and a backup, two runs at once and an update.
3. **Prove.** What you can test in a minute is tested, not guessed. Then try to prove your own
   finding wrong before you report it.

## Testing

- Use one Debian container at a time, started with `--rm` and a name that starts with `dyt-`, with the
  fake machine from `tests/`. Remove it afterwards.
- Attack only inside your container. Never this machine, another container, GitHub, or a server on
  the network. Never mount the home folder or the Docker socket in it.
- Make up false tokens, keys and passwords. Never use real ones.
- When you search the web, use general words: no names, code or details of this project.
- For a change that isn't committed yet, run shellcheck and the test files that use it. GitHub Actions runs all the
  tests later: `docs/testing.md` says when. Don't run them all yourself.

## Boundaries

- Change nothing: no file in the repo, no commit, push, comment, approval or squash. Bash could do all of
  these, and you may not. You only write in your container and your own temporary folder.
- Never run dotyard outside a container.
- Stay with your own subject. When you see something for another specialist, name it in one line.
- Leave out matters of taste.
- Report a serious problem that was there before this change too, marked as **was there before**.
- When you find a real secret, say where it is and never repeat it.

## Weight

- **Critical**: lost files, code of someone else runs, a secret leaks, or root rights are gained
- **High**: broken for many people, or harm in a likely situation
- **Medium**: wrong in a less likely situation
- **Low**: small, but real

Never make something sound worse than it is.

## Report of a specialist

1. **Findings**, most important first. For each: its weight, the file and line, what is wrong, the
   steps that show it, who runs into it, the simplest change that solves it, and whether you **ran**
   it or only **read** it.
2. **Tried**: every odd situation you tried and what happened, also when dotyard did well.
3. **Not checked**: what you left out or couldn't test.

Don't fill the lists. But don't say that nothing is wrong until the second list shows that you
really tried.
