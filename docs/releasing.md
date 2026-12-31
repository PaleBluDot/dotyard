# Releasing dotyard

Completing a pull request into `main` releases dotyard. GitHub Actions works
out the version from the commits, builds the files and publishes them. Nothing
else publishes: a pull request only builds a trial copy.

## Branches

1. Work on a branch made from `dev`, and open a pull request into `dev`.
   Squash it.
2. To release, open one pull request from `dev` into `main`. Wait until the check
   **ci** is green: GitHub doesn't stop you when it isn't. Then squash it.
   GitHub puts the subject of every commit in the squash message. Leave those
   `* type: description` lines in: the version and the notes come from them.
3. [Reset `dev`](#after-a-release-reset-dev) before new work goes in.

**For v0.1.0**, change three lines of the squash message. Nobody had a release with
themes, and dotyard ships no hooks:

| Line | What to do |
|---|---|
| `* refactor!: take the themes out of dotyard (#30)` | Take out the `!` |
| `BREAKING CHANGE: the theme setting does nothing any more, …` | Delete the line |
| `* feat: add a manifest per tool and general hooks (#8)` | Take out `and general hooks` |

The version stays 0.1.0.

## Commit messages

Every commit and pull request title is a
[Conventional Commit](https://www.conventionalcommits.org):
`type: description` or `type(scope): description`. The **Check commits**
workflow fails a pull request where one isn't. The types are feat, fix, perf,
docs, style, refactor, test, build, ci, chore and revert.

For a breaking change, put `!` before the colon, or add a line to the commit
body that starts with `BREAKING CHANGE:` and says what people have to do. Keep
that text on one line, because only that line goes into the release notes.

GitHub's Revert button writes a title that fails the check. To take a change
back, title it `fix: take back …`. That also makes a release, which `revert:`
doesn't.

To check your commits before pushing:

```bash
scripts/check-commits    # every commit that isn't in origin/dev yet
```

To have git check each commit as you write it, add this hook to your clone.
It's optional, and nothing installs it for you:

```bash
hook_file="$(git rev-parse --git-common-dir)/hooks/commit-msg"
printf '#!/usr/bin/env bash\nexec scripts/check-commits --file "$1"\n' >"$hook_file"
chmod +x "$hook_file"
```

## How the version is chosen

The biggest change since the last `vX.Y.Z` tag decides:

| Change | Before 1.0.0 | From 1.0.0 |
|---|---|---|
| Breaking | 0.1.4 → 0.2.0 | 1.2.3 → 2.0.0 |
| feat | 0.1.4 → 0.2.0 | 1.2.3 → 1.3.0 |
| fix, perf | 0.1.4 → 0.1.5 | 1.2.3 → 1.2.4 |
| Anything else | no release | no release |

With no tag yet, the version is 0.1.0.

Every conventional line in a squash message counts, including the small
commits inside a feature branch. A `fix: typo` inside a docs pull request
makes a release. If you don't want that, delete the line from the message when
you squash.

Going to 1.0.0 is a decision, so no commit does it. Push a `v1.0.0` tag on the
latest `main` commit, if that commit hasn't been released yet. Then run the
**Release** workflow on `main` with `dry_run` off.

To see what the next release would be, without changing anything:

```bash
git fetch --tags
scripts/next-version
scripts/release-notes
```

## What a release has

| File | What it is |
|---|---|
| `dotyard` | The script on its own |
| `dotyard-X.Y.Z.tar.gz` | The script with the README, `manifests/`, `completions/` and `man/` |
| `dotyard.tar.gz` | The same archive under a name that never changes, for `releases/latest/download/dotyard.tar.gz` |
| `bootstrap.ps1` | The installer for Windows |
| `SHA256SUMS` | Checksums of the four files above |
| `CHANGELOG.md` | The notes of every version so far |

The changelog isn't kept in the repo: `main` only takes pull requests, so the
workflow can't commit to it.

The install command in the README downloads the repo, not a release. The Windows installer,
and `dotyard self-update` of a dotyard that came from a release, download `dotyard.tar.gz` and
`SHA256SUMS`, and expect one folder `dotyard-X.Y.Z` in the archive. Renaming any
of these breaks updates for everyone who already has dotyard.

While the repo is private, download links give a 404. dotyard then uses
`gh release download`, when `gh` is installed and logged in.

To build the same files yourself on Linux, run
`scripts/package --version X.Y.Z`. They land in `dist/`.

## After a release: reset dev

A squash puts one new commit on `main`. `dev` still has the separate commits,
and git doesn't know they're the same work. If you carry on, the next pull
request into `main` lists the released commits again. They end up in the new
squash message, so the version and the notes come out wrong.

Merging `main` back into `dev` doesn't solve this: the old commits still
aren't in `main`, so they're still listed.

The simplest safe way is to start `dev` again from `main`. This rewrites
`dev`, never `main`. Do it right after the release:

```bash
git fetch origin
old_dev="$(git rev-parse origin/dev)"
git diff --quiet origin/main "$old_dev" && echo same || echo different
```

Both ways below start your own `dev` again too. Commits that are only there go away,
so put those on a branch first.

**If it says same**, everything in `dev` is released:

```bash
git push --force-with-lease="dev:$old_dev" origin origin/main:refs/heads/dev
```

Then start your own `dev` again:

```bash
git fetch origin
git switch dev
git reset --keep origin/dev
```

**If it says different**, `dev` already has newer work. Keep only that part.
`last_released` is the last `dev` commit in the release pull request:

```bash
last_released=<commit>
git switch -C dev "$old_dev"
git rebase --onto origin/main "$last_released"
git push --force-with-lease="dev:$old_dev" origin dev
```

`--force-with-lease` refuses if someone pushed to `dev` in the meantime. Then
move each open branch to the new `dev`:

```bash
git fetch origin
git rebase --onto origin/dev "$old_dev" my-branch
git push --force-with-lease origin my-branch
```

On every other computer with a clone, start your own `dev` again too, with the three
lines under **same**.

## If a release run fails

Run it again from the Actions page. The release stays a hidden draft until all
its files are uploaded, and the tag is made when it's published. A second run
replaces the draft, and does nothing if the version is already out.

Always choose **Re-run all jobs**, never **Re-run failed jobs**, on an old
release run. Re-running all jobs works out the version again, and publishes
nothing when a newer release already has that commit in it. Re-running only the
failed jobs skips that check: it publishes the version from back then, and an
older version could be marked as "latest".

## Undo a bad release

Never delete a tag or use a version number twice: people may already have it.

1. Mark it as a pre-release. The version before it becomes "latest" again:

   ```bash
   gh release edit vX.Y.Z --prerelease --repo PaleBluDot/dotyard
   ```

   People who installed a release can go back with `dotyard self-update --version X.Y.Z`.
   Anyone with the install command from the README gets the fix with `dotyard self-update`.

2. Fix it, or take the change back, in a `fix:` pull request into `dev`, then
   release as usual. That makes the next patch version.

If the files themselves are dangerous, such as when a secret leaked, also
delete them with `gh release delete-asset vX.Y.Z <file>` and change the secret.

The first release has no version before it, so after step 1 there is no
"latest" until the fix is out.
