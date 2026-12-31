---
name: final-review
description: Reviews all of dotyard with the whole team, by area, before dev goes into main.
disable-model-invocation: true
argument-hint: "[area, or nothing for everything]"
---

Run the final review of dotyard on `dev`. Area: $ARGUMENTS (nothing means all of them).

The owner typed this command. It lets you review, and fix bugs with small pull requests into `dev`.
It never lets you complete the pull request from `dev` into `main`.

**Only bugs that cause trouble when dotyard runs are fixed now.** Anything else that is found but works
as it is becomes a task for the next release. After a release, only critical bugs get a hotfix.

## Before you start

Every pull request into `dev` is finished, and no agent is building. Otherwise stop and say what is
still open.

## The areas

1. Installing and removing: `src/packages`, `src/link`, `src/backup`
2. Settings and manifests: `src/config`, `manifests`
3. Getting and testing dotyard: `src/setup`, `bootstrap.ps1`, `scripts`, `packaging`, `.github`, `tests`
4. What the user sees: `src/ui`, `src/commands`, `src/core`, `src/main.sh`, `src/modules.list`, the
   `dotyard` launcher, `docs`, `README.md`

For each area, in this order:
1. Start the `reviewer` for the final review of that area. It calls all three specialists. That makes four
   of the five places, so start nothing else until their reports are in.
2. When the specialists disagree, or a finding is about how dotyard should work, ask the owner. When
   the reports list nothing, go to step 6.
3. Start the `refactorer` with the area, the paths of all the reports, and the owner's answers. When
   it finds no bug to fix now, go to step 6. Before each commit, start `code-reviewer` with the path of
   its worktree, and send back what it finds. When nothing is left, tell the refactorer to commit, push
   and open one small pull request into `dev`. Wait until every check on its newest commit passes.
4. After a critical or high finding, let the specialist who found it look at the fix.
5. Ask the owner before you squash the pull request, unless they said that you may.
6. Make a task for the next release of each finding that the refactorer left for it. Tell the owner in a
   few lines what was found, what is fixed, and what became a task.

An area is done when no bug that causes trouble when dotyard runs is open. Don't start the next one before that.

## At the end

Write one summary for the owner: what was found and fixed, the tasks for the next release, the decisions that
wait for them, and what nobody could test. Then say plainly whether `dev` is ready for `main`.
