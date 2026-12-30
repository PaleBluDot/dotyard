---
name: final-review
description: Reviews all of dotyard with the whole team, by area, before dev goes into main.
disable-model-invocation: true
argument-hint: "[area, or nothing for everything]"
---

Run the final review of dotyard on `dev`. Area: $ARGUMENTS (nothing means all of them).

The owner typed this command. It lets you review, and fix what is found with small pull requests
into `dev`. It never lets you complete the pull request from `dev` into `main`.

## Before you start

Every pull request into `dev` is finished, and no agent is building. Otherwise stop and say what is
still open.

## The areas

1. Installing and removing: `src/packages`, `src/link`, `src/backup`
2. Settings and manifests: `src/config`, `manifests`
3. Getting dotyard itself: `src/setup`, `bootstrap.ps1`, `scripts`, `packaging`, `.github`
4. What the user sees: `src/ui`, `src/commands`, `src/theme`, `src/core`, `docs`, `README.md`

For each area, in this order:
1. Start the `reviewer` for the final review of that area. It calls all three specialists. That makes four
   agents, so start no other one until its report is in.
2. Give the report to the `refactorer`, as one small pull request into `dev`.
3. After a critical or high finding, let the specialist who found it look at the fix.
4. Ask the owner before you squash the pull request, unless they said that you may.
5. Tell the owner in a few lines what was found, and what is fixed.

An area is done when no critical or high finding is open. Don't start the next one before that.

## At the end

Write one summary for the owner: what was found and fixed, what is left and why, the decisions that
wait for them, and what nobody could test. Then say plainly whether `dev` is ready for `main`.
