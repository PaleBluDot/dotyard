# Set up SSH

SSH is the way to sign in to another computer from a terminal. `dotyard ssh` sets it up in
three steps. Without a word after it, it shows how things are and offers what is missing:

```text
SSH on this computer (laptop)
  its key         ~/.ssh/id_ed25519.pub
  ssh-agent       on, with this computer's key
  registered      no
  may sign in     0 key(s)
Next: dotyard ssh register   lets your other computers find this one
```

Each step can be done on its own. When it is done already, it changes and asks nothing.
`-d` shows what a step would do.

## 1. A key for this computer

```bash
dotyard ssh keys
```

A key takes the place of a password. It has two parts: the private key stays with you, and
the public key goes to the computers and websites where you want to sign in.

dotyard uses the key that is in `~/.ssh`: one with the name of this computer, then the ones
that ssh uses by itself, such as `id_ed25519`, then the first other one. When there is
none, it asks to make one. `ssh-keygen` then asks for a passphrase, which dotyard never
sees.

Then it loads the key into the ssh-agent, the program that keeps your key ready so that you
type the passphrase only once. After a restart the agent can be empty: run
`dotyard ssh keys` again. When the agent is off and your Linux has one, dotyard asks to turn
it on, and says which line your shell's startup file needs.

## 2. Make this computer known

```bash
dotyard ssh register
```

After this, `ssh laptop` works on your other computers. dotyard shows the lines for the SSH
config in your dotfiles repo (`config/ssh/config`), and adds them after a yes:

```text
Host laptop
    HostName 192.0.2.10
    User me
```

Everybody who can read your repo sees them. To keep them out of it, use a password manager:
see below. dotyard doesn't commit: do that yourself, and run `dotyard update` on your other
computers.

| Flag | What it does |
|---|---|
| `--ip <address>` | Use this address, when dotyard finds the wrong one |
| `--tailscale` | Use the address that this computer has in Tailscale |
| `--user <name>` | The user to sign in as. Normally you |
| `--port <number>` | The port. Normally 22 |

A name that is in the file already is never added again. To change its lines, edit the file.
dotyard only looks in that file, not in files that it includes.

When `gh` is logged in, dotyard also offers to add this computer's public key to your GitHub
account.

## 3. Choose who may sign in here

```bash
dotyard ssh allow
```

This shows the public keys that dotyard knows: the `.pub` files in `~/.ssh`, or the keys in
your password manager. Whoever has one that you switch on can sign in to this computer as
you. The list only comes back when there is a new key. To see it anyway:
`dotyard ssh allow --change`.

You can also name what to allow. These come next to the ones that are allowed already:

```bash
dotyard ssh allow ~/Downloads/phone.pub
dotyard ssh allow "ssh-ed25519 AAAA... phone"
dotyard ssh allow phone                          # a name from the list
```

dotyard writes only between its own two lines in `~/.ssh/authorized_keys`. Your other lines
are never changed. Before each change the old file is kept next to it, as
`authorized_keys.bak-` and the time. When no key would be left, dotyard asks first: you could
lock yourself out.

This computer also needs an SSH server that is on. dotyard doesn't install or change it.

## With a password manager

Choose one first: see [Secrets from a password manager](passwords.md). Then say which vaults
to use:

```bash
dotyard config set ssh_key_vault "My Keys"
dotyard config set ssh_server_vault Servers
```

- **`ssh_key_vault`** has your SSH keys. This computer's key has the name of the computer.
  `dotyard ssh keys` asks to make it when it isn't there. The private key goes from the
  manager straight into the ssh-agent and is never on the disk; only the public key is
  written, to `~/.ssh/<name>.pub`. When git signs with a key in that vault
  (`user.signingkey = key::...`), that one is loaded too.
- **`ssh_server_vault`** gets an item for each computer that you register, with the fields
  `hostname`, `username` and `port`. The SSH config then has references such as
  `{{ secret://Servers/laptop/hostname }}`. Without this setting the values themselves go in
  the file.

The name of a vault can have letters, numbers, spaces, `.`, `_` and `-`. For one with
another name, use its id.

When 1Password's own app is running with its ssh-agent on, dotyard uses that agent and loads
nothing.
