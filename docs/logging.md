# Where dotyard logs

Every run is written down in two places: in a log file, on every system, and in
the system's journal, on Linux with systemd. These write in
neither: `--version`, `--help`, a wrong flag or command, and the commands that only
print (`info`, `list` and `gen-completions`).

## The log file

`~/.local/state/dotyard/dotyard.log` has everything: every message, every command
that was run and its output, also what the terminal only shows with `--verbose`.
`log_file` under `[[settings]]` in dotyard.conf puts it somewhere else.

Only you can read the log. dotyard also closes its own folder,
`~/.local/state/dotyard`, for other users. A folder that you chose with `log_file`
keeps its rights.

## The journal

The journal has only what you would want to see on another machine:

| What | Priority |
|---|---|
| The start of a run, with its command line. For `init` only its name | `info` |
| What the run changed, such as a tool that was linked | `notice` |
| Warnings | `warning` |
| Errors | `err` |
| The end of a run, with its exit code | `info`, or `err` when it isn't 0 |

A run that changes nothing sends two messages, its start and its end. A dry run
sends those two and its warnings and errors. The output of commands and hooks,
tables and debug messages are only in the log file.

```bash
journalctl -t dotyard                    # every run
journalctl -t dotyard -f                 # wait for new messages
journalctl -t dotyard -p warning         # only warnings and errors
journalctl -t dotyard --since today -o short-iso
```

A server that forwards its journal, for example to Graylog, sends these messages
along without any setup in dotyard. Filter on the identifier `dotyard`
(`SYSLOG_IDENTIFIER` in the journal).

dotyard sends each message with the `logger` command. Without that command or
without a journal, as on macOS, in Git Bash and in most containers, it skips this
without a message. When sending fails, the run goes on as usual.

## Secrets

Other users of a machine may be able to read its journal, so:

- What 1Password's `op` prints is never sent to the journal. The values it fills in
  are in no log at all.
- A user name and password, or a token, in a URL is taken out of both logs. So is
  everything from the `?` in a URL.
- `dotyard init` refuses an address with a password in it, and shows and logs only
  addresses that it accepts.
- The output of a hook goes to the log file. A hook must not print secrets.
