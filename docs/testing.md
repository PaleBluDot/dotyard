# Testing dotyard

The tests run in containers, so they can't touch your home folder or your
packages. You need Docker and git, nothing else.

```bash
tests/run                    # lint, current-bash and debian, as on GitHub
tests/run lint bash-3.2      # only these
DOTYARD_BIN=~/Downloads/dotyard tests/run current-bash    # test another file
```

| Name | What it does |
|---|---|
| `lint` | Syntax check with Bash 5.3 and 3.2, shellcheck, actionlint and `scripts/check-manifests` |
| `current-bash` | The command-line tests, on Debian's Bash 5 |
| `bash-3.2` | The same tests with the oldest Bash that dotyard supports |
| `launcher` | The same tests with the `dotyard` file from the repo, which loads `src/` |
| `debian`, `fedora`, `arch` | Installs and removes real packages on that distro |

All except `launcher` test the one file that `scripts/build` makes. The first
run downloads and builds the images, which takes a few minutes. They are kept
for the next run, as `dyt-tests-image-...`, and updated once a day. The
containers are removed when a run ends.

To run one test file, build the image once and name the file:

```bash
docker build --target debian --tag dyt-tests-image-debian tests
docker run --rm --volume "$PWD:/project:ro" --workdir /project dyt-tests-image-debian \
  /opt/test-tools/bats/bin/bats tests/command-line/fonts.bats
```

Add `--filter "part of the name"` before the file for only some of its tests.

Started any other way, the tests refuse to run: they look for a file that only
exists in their own images, or for a GitHub-hosted runner.

## What is where

| Path | What it holds |
|---|---|
| `tests/command-line/` | Fast tests of every command, with a pretend package manager and sudo. `run-hooks.bats` tests when dotyard runs a hook, `check-manifests.bats` runs that script, `read-conf-file.bats` tests the reader of `.conf` files, and `setup-steps.bats` tests fonts, the password manager and repos in setup |
| `tests/real-packages/` | One machine from new to wiped, with the real ones |
| `tests/fake-machine.bash` | Makes the fake home, runs dotyard on it, and has the `assert_` checks |
| `tests/fake-release.bash` | Makes pretend releases of dotyard, to install and update from |
| `tests/fake-commands/` | The pretend package manager, sudo, curl, gh, gum, logger and 1Password's op |
| `tests/fixtures/dotfiles/` | A dotfiles repo with three tools: git, starship and fd |
| `tests/fixtures/manifests/` | Manifests with a mix of links for those tools. `use-manifests.bats` uses the shipped ones |
| `tests/Dockerfile` | The images |
| `tests/install-test-tools` | Downloads bats in a fixed version, and checks it |
| `tests/require-container.bash` | Refuses to run anywhere else |

## Add a test

Put it in the file in `tests/command-line/` that fits, or make a new one that
starts like the others:

```bash
load ../fake-machine

setup() {
  create_fake_machine
}

@test "unlink puts the backup back" {
  echo "my own" >"$FAKE_HOME/.gitconfig.bak"
  dotyard link git
  run --separate-stderr dotyard unlink git
  assert_exit_code 0
  assert_file_text "$FAKE_HOME/.gitconfig" "my own"
}
```

- Test through the command line, and check files, output and exit codes. Don't
  call dotyard's own functions: then its code can change without the tests.
  Only `read-conf-file.bats` does, because `scripts/check-manifests` uses that
  reader too, `password-manager.bats`, for functions that no command uses yet, and
  tests that go through every command, which use `list_commands`.
- Use the `assert_` functions, not `[[ ... ]]`. In Bash 3.2 a `[[ ... ]]` that is
  false doesn't stop a test, unless it is the last line.
- `dotyard` runs without a terminal. `dotyard_with_answer y link git` runs it on
  one and types `y`.
- Keep the test dotfiles repo free of anything personal. When dotyard needs
  more than that repo has, dotyard still has something personal in it.
- A test that finds a bug you don't fix right away gets a `skip` with the reason.

## On GitHub

`.github/workflows/ci.yml` runs on one Debian machine:

| Pull request into | What runs |
|---|---|
| `dev` | Only `lint`, which is quick |
| `main` | Everything: `lint`, `current-bash` and `debian` |

The pull request from `dev` into `main` gets a new full run after every change that
goes into `dev`. So look at that run after each one: a test that broke shows there.
The job is called `ci`, and that is the one to require before a merge.

Off for now: Bash 3.2, `launcher`, Fedora and Arch, which still run when you
name them, and macOS. So a mistake that only shows up there isn't found on
GitHub.

## Lint settings

`.shellcheckrc` lists the shellcheck rules that are off, with the reasons.
shfmt isn't used: it would rewrite more than a thousand lines of the current
code.
