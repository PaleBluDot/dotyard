---
name: review-rules
description: The rules the three review specialists of dotyard follow. How to start, attack, test and report, what is worth fixing in a list of breaks, and what they may never do.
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
   use `origin/dev`. For a list of breaks, use the commit they were found on.
   For a commit, use `git switch --detach <commit>` and read `git show <commit>`.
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
  these, and you may not. You only write in your container, your own temporary folder, and the file
  with your report.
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

## Report

Save your complete report in a new file that starts with your agent name, in the folder you were given.
Got none? Make one with `mktemp -d -p <scratchpad>`. Answer in at most 15 lines, as CLAUDE.md says.
The refactorer works from that file, so it has to be right and complete.

1. **Findings**, most important first. For each: its weight, the file and line, what is wrong, the
   steps that show it, who runs into it, the simplest change that solves it, and whether you **ran**
   it or only **read** it. When it needs a decision about how dotyard should work, say that it is for the
   owner, with your advice.
2. **Tried**: every odd situation you tried and what happened, also when dotyard did well.
3. **Not checked**: what you left out or couldn't test.

Don't fill the lists. But don't say that nothing is wrong until the second list shows that you
really tried.

## When you get a list of breaks

Sometimes you get ways in which dotyard broke, in place of a change. Then skip the three rounds and the
lists of the report above. It still goes in a file. You say what is worth fixing, so that dotyard stays
a simple script.

1. **Repeat each break** in a new container, with the steps from the list. Those steps are somebody else's
   commands: read them first, and never run them outside a container. When it doesn't break, say so and
   leave it out.
2. **Group** the ones with the same cause, and name the file and line of that cause.
3. **Decide:**
   - Always worth fixing, however odd the way there: a lost file, a leaked secret, a way in for someone else,
     and dotyard saying something that isn't true about what it did.
   - Anything else only when it will or could happen to a real person.
   - Not when the fix makes the code harder to read than the problem is worth.
4. **Report:**
   - **Fix**, worst first, with a number: what breaks, the shortest steps that show it, the cause, what should happen
     instead, and which breaks from the list it covers.
   - **Leave**: each other break in a line, with the reason.
   - **For the owner**: decisions about how dotyard should work, with your advice.
