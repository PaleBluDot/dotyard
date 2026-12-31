# Secrets from a password manager

A config file can need a password or a token that must not be in your dotfiles repo. Put
a reference in the file instead. `dotyard link` then writes a copy with the real value,
outside the repo, that only you can read.

You don't need a password manager for anything else. dotyard uses none until you choose
one.

## Choose one

In `~/.config/dotyard/dotyard.conf`:

```ini
[[settings]]
password_manager = 1password
```

| Value | What it uses |
|---|---|
| `none` | Nothing. The same as leaving the line out |
| `1password` | 1Password's command line program, `op`. Install it and add your account to it first |

`dotyard setup` only asks which password manager you have when a config of a picked tool
has secrets to fill in and `password_manager` isn't set yet. Change it with
`dotyard config set password_manager 1password`.

## Use a secret in a config file

In `config/ssh/config` in your dotfiles repo, for example:

```text
Host my-server
  HostName {{ secret://Private/My server/address }}
```

The three parts are the vault, the item and the field.

- `secret://` goes to the password manager you chose. Without one, that file is skipped
  with a message, and what is there stays.
- `op://` always means 1Password, whatever you chose:
  `{{ op://Private/My server/address }}`.
- Put every reference inside `{{ }}`. For `op://` that isn't needed, but it can then have
  only letters, numbers, `.`, `_` and `-` in it, and no spaces.
- The value goes in exactly as it is, also with quotes, a `$` or a line break in it. Your
  config has to accept that.
- When a secret can't be found, the old file stays as it was.
- A reference can't have a `?`, a `$`, an arrow (`->` with spaces around it), control
  characters or characters that change the direction of text in it, and can't ask for the
  field `private key`. A private key never goes in a config file.
- The file is filled in again when its source in the repo changes. After you change a
  value in your password manager, or choose another one, run
  `dotyard link --force <tool>`.
- `dotyard add` refuses a config that has a filled-in file or its backup in it, also with
  `--force`. Otherwise the real value would end up in your repo. It goes by the place of
  the file, so also when a program changed what is in it. If you don't use secrets in that
  file any more, take its lines out of `~/.local/state/dotyard/used-secrets`.

### Link the file by itself

dotyard only fills in a file that is linked by itself. The `ssh` manifest does that with
`config = ~/.ssh/config`. A tool without a `[[link]]` section gets one link to its whole
folder, and then the program reads the file from your repo, with the reference still in it.
`dotyard link` warns about that, and `dotyard doctor` shows it as a problem. They only look
at references inside `{{ }}`: a script can have `op://` without them, for `op read`.

For such a tool, name the files in `~/.config/dotyard/dotyard.conf`:

```ini
[[my-tool.link]]
config = ~/.config/my-tool/config
colors = ~/.config/my-tool/colors
```

Then run `dotyard link my-tool`. These lines replace the link to the whole folder, so write
one for each file or folder in it that you need. A folder with a secret in it needs a line
for each of its files too. When a folder in it, or a folder of another tool, was linked
before, `dotyard link` stops and shows the command that removes that link. A backup of your older folder, such as `~/.config/my-tool.bak`,
stays where it is: `dotyard unlink` names it, but doesn't put it back.

## You see which secrets your repo asks for

Your dotfiles repo decides which secrets go in which file. So before dotyard gets one for a
file for the first time, it shows them all and asks once:

```text
  Your dotfiles repo asks for these secrets, for these files:
    secret://Private/My server/address -> ~/.ssh/config
Get these secrets and put them in these files? [y/N]
```

- After a yes, dotyard asks again only for a secret that is new, or that goes in another
  file. It remembers the references, not the values, in `~/.local/state/dotyard/used-secrets`.
- After a no, those files are left alone.
- In `dotyard setup` they are in the summary, and its yes counts for them. A file that
  waits, because no password manager is chosen or its program isn't installed, is there too.
  The rest of the tool is set up, and at the end setup says how to fill in that file.
- `--dry-run` shows them without asking. `--force` shows them and goes on.
- Without a terminal, a file with a new secret is left alone, with a message.

## Signing in to 1Password

dotyard asks for your 1Password password when it needs it, at most once in a run. When the
run ends, the session is gone. Hooks, package managers and other programs that dotyard
starts don't get it, also not when your shell was signed in already. A hook that uses `op`
has to sign in itself.

To stay signed in until shutdown on Linux, add this under `[[settings]]`:

```ini
keep_password_session = true
```

dotyard then keeps the session in `$XDG_RUNTIME_DIR/dotyard-op-session`, for its next
runs, and a background process keeps it from ending. That file is in memory, and only you
can read it. Until shutdown, every program that runs as you can read your vaults.

After you take the setting away or make it `false`, that session ends the next time dotyard
needs 1Password, and otherwise within 20 minutes. dotyard never touches a session that you
saved yourself.

## Add a password manager to dotyard

This is for work on dotyard itself. dotyard never loads a password manager from your own
folders or your dotfiles repo.

1. Add one word to `PASSWORD_MANAGERS` in `src/config/sections/settings.sh`. It can have
   only letters, numbers and `_` in it.
2. Write `src/passwords/<word>.sh`, and add it to `src/modules.list`.
3. Name it in the text for a new `dotyard.conf`, in `src/config/write-machine-config.sh`,
   and in the table under "Choose one" on this page.

The comment at the top of `password-manager.sh` lists the five functions that the new file
needs. `src/passwords/1password.sh` is an example.
