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

## Use a secret in a config file

```ini
token = {{ secret://Private/GitHub/token }}
```

The three parts are the vault, the item and the field.

- `secret://` goes to the password manager you chose. Without one, that file is skipped
  with a message, and what is there stays.
- `op://` always means 1Password, whatever you chose:
  `{{ op://Private/GitHub/token }}`.
- In a file with both, put every reference inside `{{ }}`.
- The value goes in exactly as it is, also with quotes, a `$` or a line break in it. Your
  config has to accept that.
- When a secret can't be found, the old file stays as it was.
- The file is filled in again when its source in the repo changes. After you change a
  value in your password manager, or choose another one, run
  `dotyard link --force <tool>`.

## Signing in to 1Password

dotyard asks for your 1Password password when it needs it, at most once in a run. On
Linux it keeps the session until shutdown, in `$XDG_RUNTIME_DIR/op-session`, so that other
shells and runs don't ask again. That file is in memory, and only you can read it. Until
shutdown, every program that runs as you can read your vaults.

## Add a password manager to dotyard

This is for work on dotyard itself. dotyard never loads a password manager from your own
folders or your dotfiles repo.

1. Add one word to `PASSWORD_MANAGERS` in `src/passwords/password-manager.sh`.
2. Write `src/passwords/<word>.sh`, and add it to `src/modules.list`.

The comment at the top of `password-manager.sh` lists the five functions that the new file
needs. `src/passwords/1password.sh` is an example.
