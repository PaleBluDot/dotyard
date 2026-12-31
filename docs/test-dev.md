# Test dev on a real computer

How to test dotyard from the branch `dev`, before it is released. Use a new computer, or one
that you can set up again: dotyard installs packages, links configs and can change your login
shell.

## 1. Make the test file

In a clone of this repo, on Linux:

```bash
git fetch origin && git switch --detach origin/dev
scripts/build-test-file owner/dotfiles
```

Put your own GitHub name and dotfiles repo in place of `owner/dotfiles`. This makes
`dist/test-dev`: one file with dotyard in it, so the new computer needs no login for it.

## 2. Run it

Copy `test-dev` to the new computer, with a USB stick or
`scp dist/test-dev you@new-computer:`. On Arch, run `sudo pacman -Syu` first. Then run it:

```bash
bash test-dev
```

It installs git when it is missing, puts dotyard in place, gets your dotfiles, starts the setup
and ends with `dotyard doctor`. Stopped the setup? Run the file again: it goes on with the same
dotfiles.

Does git ask for a username? Then the repo is private, or its name is wrong. Press Ctrl-C. For
a private repo, install `gh`, run `gh auth login`, and run the file again.

Setup may first ask to install gum, which draws nicer lists. Apart from that, no tool is
installed or linked until you say yes to the summary.

Is `dotyard` not found in a new terminal? Then add this line to the settings file of your
shell, `~/.bashrc`, `~/.zshenv` or `~/.config/fish/config.fish`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## 3. What to try

1. **Setup:** pick a few tools, the login shell and, on a computer with a desktop, a font.
   Is each question clear? Is the summary what you expect? git is switched on already when
   it is in your dotfiles, because the script installed it.
2. **`dotyard setup` again:** is everything you picked still switched on?
3. **`dotyard link`:** a second run should have nothing left to do.
4. **`dotyard doctor`:** does it find problems? `dotyard doctor fix` repairs what it can.
5. **`dotyard unlink <tool>`**, and then `dotyard link <tool>` to get it back.
6. **`dotyard update`:** gets the newest version of your dotfiles repo.
7. **Restart the computer**, and open a new terminal. Do your shell and tools work? Is
   `dotyard` not found? See the end of step 2.

Add `-d` to `link`, `unlink`, `update` or `wipe` to see what it would do first.

## 4. When something goes wrong

Write down the command, what you expected and what happened. These help too:

```bash
dotyard --version
dotyard doctor
tail -n 100 ~/.local/state/dotyard/dotyard.log
```

Read them before you share them: they can have the names of your folders and tools in them.

## Test a newer dev

Make the file again with the newest `dev`, copy it, and run it. It replaces the older test
version, and keeps your settings.

Don't run `dotyard self-update` while testing: it replaces dev with the last release. When you
are done testing, that is how you go on with the release.

## Start over

```bash
dotyard wipe -d     # shows what it would undo
dotyard wipe        # undoes it, after you type the computer's name
```

This removes the links, packages and fonts that dotyard installed, and puts your backups back.
It keeps the packages of the tools you made required, your login shell, your settings and the
log. gum can stay too. To go back to bash on Linux: `chsh -s /bin/bash`.

It also removes the `dotyard` command. Run the test script again to get it back.

To test as on a new computer, also delete `~/.config/dotyard` and `~/.local/state/dotyard`
after the wipe, and run the script again. The last folder has the log, so copy that
first if you need it. Your dotfiles repo stays where it is.
