# Test dev on a real computer

How to test dotyard from the branch `dev`, before it is released. Use a new computer, or one
that you can set up again: dotyard installs packages, links configs and can change your login
shell.

## 1. Install it

On Arch, run `sudo pacman -Syu` first. Then run this on the new computer:

```bash
curl -fsSL https://raw.githubusercontent.com/PaleBluDot/dotyard/dev/install | DOTYARD_BRANCH=dev bash
```

To test another branch, put its name in both places where it says `dev`.

It installs git when it is missing, puts dotyard in place, asks which dotfiles repo to use or
starts a new one, and goes straight on into the setup. Stopped the setup? Run
`dotyard setup`, or the same command again.

Does git ask for a username? Then the dotfiles repo is private, or its name is wrong. Press
Ctrl-C. For a private repo, install `gh`, run `gh auth login`, and run the command again.

Setup may first ask to install gum, which draws nicer lists. Apart from that, no tool is
installed or linked until you say yes to the summary.

Is `dotyard` not found in a new terminal? Then add this line to the settings file of your
shell, `~/.bashrc`, `~/.zshenv` or `~/.config/fish/config.fish`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## 2. What to try

1. **Setup:** pick a few tools, the login shell and, on a computer with a desktop, a font.
   Is each question clear? Is the summary what you expect? git is switched on already when
   it is in your dotfiles, because the install command put it there.
2. **`dotyard setup` again:** is everything you picked still switched on?
3. **`dotyard link`:** a second run should have nothing left to do.
4. **`dotyard doctor`:** does it find problems? `dotyard doctor fix` repairs what it can.
5. **`dotyard unlink <tool>`**, and then `dotyard link <tool>` to get it back.
6. **`dotyard update`:** gets the newest version of your dotfiles repo.
7. **Restart the computer**, and open a new terminal. Do your shell and tools work? Is
   `dotyard` not found? See the end of step 1.

Add `-d` to `link`, `unlink`, `update` or `wipe` to see what it would do first.

## 3. When something goes wrong

Write down the command, what you expected and what happened. These help too:

```bash
dotyard --version
dotyard doctor
tail -n 100 ~/.local/state/dotyard/dotyard.log
```

Read them before you share them: they can have the names of your folders and tools in them.

## Test a newer dev

Run `dotyard self-update`, or the command from step 1 again. Both get the newest version of the
branch you installed, and keep your settings.

## Start over

```bash
dotyard wipe -d     # shows what it would undo
dotyard wipe        # undoes it, after you type the computer's name
```

This removes the links, packages and fonts that dotyard installed, and puts your backups back.
It keeps the packages of the tools you made required, your login shell, your settings and the
log. gum can stay too. To go back to bash on Linux: `chsh -s /bin/bash`.

It also removes the `dotyard` command. Run the command from step 1 again to get it back.

To test as on a new computer, also delete `~/.config/dotyard` and `~/.local/state/dotyard`
after the wipe, and run the command again. The last folder has the log, so copy that
first if you need it. Your dotfiles repo stays where it is.
