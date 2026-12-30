---
name: final-review
description: Checkpoint 2. Reviews all of dotyard with the whole team, in four rounds, before dev goes into main.
disable-model-invocation: true
argument-hint: "[area, or nothing for everything]"
---

Run the final review of dotyard on `dev`. Area: $ARGUMENTS (nothing means all of them).

The owner typed this command. It lets you review, and fix what is found with small pull requests
into `dev`. It never lets you complete the pull request from `dev` into `main`.

## Before you start

Every pull request into `dev` is finished, and no agent is building. Otherwise stop and say what is
still open.

The areas, one at a time and in this order:
1. Installing and removing: `src/packages`, `src/link`, `src/backup`
2. Settings and manifests: `src/config`, `manifests`
3. Getting dotyard itself: `src/setup`, `bootstrap.ps1`, `scripts`, `packaging`, `.github`
4. What the user sees: `src/ui`, `src/commands`, `src/theme`, `src/core`, `docs`, `README.md`

## Four rounds

| Round | Question | Specialists |
|---|---|---|
| 1 | Can it do harm? | `security`, `data-safety`, `privacy` |
| 2 | Does it work? | `code`, `test`, `compatibility` |
| 3 | Is it lean? | `simplicity`, `performance`, `release` |
| 4 | Is it good to use? | `experience`, `accessibility`, `docs` |

Do one round for all areas before the next round starts. For each round:
1. Start the `reviewer` for checkpoint 2, with the round and one area. One reviewer at a time: with its
   three specialists that makes four agents.
2. Give its report to the `refactorer`, as one small pull request into `dev` for each area.
3. After a critical or high finding, let the specialist who found it look at the fix.
4. Ask the owner before you squash these pull requests, unless they said that you may.
5. Tell the owner in a few lines what the round found, and what is fixed.

A round is done when no critical or high finding is open. Don't start the next one before that.

## At the end

Write one summary for the owner: what was found and fixed, what is left and why, the decisions that
wait for them, and what nobody could test. Then say plainly whether `dev` is ready for `main`.
