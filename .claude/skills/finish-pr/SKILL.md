---
name: finish-pr
description: Takes one finished pull request into dev through review, fixes and checks, then squashes it.
disable-model-invocation: true
argument-hint: "[pull request number]"
---

Finish pull request #$ARGUMENTS of dotyard.

The owner typed this command. That is their permission to squash this one pull request into
`dev`, and nothing else. Follow the steps in order and skip none.

## 1. Check that it can start

Look at the pull request with `gh`. Stop and tell the owner when:
- there is no number, or more than one
- it isn't open
- it doesn't go into `dev`. A pull request into `main` is never completed here.
- an agent is still building it

## 2. Review

Start the `reviewer` agent with the pull request number, its branch, and what it is meant to do.
It calls one to three specialists and passes on their answers, with the paths of their reports.
Those count toward the limit of five agents: CLAUDE.md says how the places are used. Wait for the
reports.

## 3. Fix and simplify

- When the specialists disagree, or a finding is about how dotyard should work, ask the owner first.
  Don't decide it yourself.
- When the reports list something, start the `refactorer` agent with the number, the branch,
  the paths of all the reports, and the owner's answers. Wait for it.
- The refactorer reports before it commits. Start `code-reviewer` with the path of its worktree,
  and send the refactorer what it finds. Repeat this until nothing is left to
  fix in this change. A finding that is wrong, or was there before, doesn't hold up the commit: put it
  in the report with the reason. Then tell the refactorer to commit and push. Do this for every later
  fix too, also in step 4.
- When the reports list nothing, go to step 4.
- After a critical or high finding, start only the specialist who found it once more, to look at
  the fix. When the refactorer says that other new code needs a look, give that to the same
  specialist. Then let the refactorer fix what it finds.

## 4. Wait for the checks

Every check on the newest commit has to pass. Skipped is fine for the release job. When one
fails, or the branch conflicts with `dev`, send that to the refactorer. Never squash with a
failed or missing check.

## 5. Squash into dev

- Right before the squash, look again: it is open, its base is `dev`, and its newest commit is the one
  that was checked. Otherwise stop.
- Always a squash, with the exact commit that was checked, through
  `gh api -X PUT repos/{owner}/{repo}/pulls/NUMBER/merge` with `merge_method=squash` and
  `sha`.
- The title is the pull request's title and its number, such as
  `feat: archive tools you no longer use (#23)`.
- The message says in a few plain lines what changed for the user. Don't start a line with
  `* `: the release script counts each of those as a change of its own.
- No Claude credit.

## 6. Clean up and report

- Remove the worktrees of these agents and their `worktree-agent-` branches, but only when
  everything in them is pushed.
- Tell the owner in a few lines: what is in `dev` now, what the review found that mattered,
  what they will notice, and what isn't tested.
