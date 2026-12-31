# Writes RESTORE.md in a backup: how to put it back, for someone who has only the
# drive and a new system.

# Prints the text of RESTORE.md. Every backquote in it has a backslash, because
# Bash would run what is between them.
print_restore_guide() {
  local saved_output
  cat <<EOF
# Restore this backup

Made by dotyard $DOTYARD_VERSION on $(current_timestamp), on the machine
$(print_short_hostname), by the user $(id -un).

**This folder holds passwords and keys as plain text.** Keep it private, and
delete it when you don't need it any more.

## After a reinstall

1. Make a user with the same name and the same home folder: $HOME
2. Install git and dotyard. The README of dotyard says how.
3. Clone your dotfiles repo to the place where it was:

       git clone <address of your repo> $DOTYARD_REPO

   Don't use \`dotyard init\` for this. It writes a new dotyard.conf, and restore
   then skips the older one in this backup, with your list of tools.
4. Run this from the folder above this one:

       dotyard restore $(basename "$BACKUP_FOLDER")

5. Run \`dotyard link\` to install your tools and link their configs.

restore checks the backup first. It never replaces a file that is newer than the
one in the backup, and at the end it lists what it skipped. Files of a user that
doesn't exist yet are skipped too: install that program, then run restore again.

## By hand

- \`files/\` has every file at its full path. \`file-list.tsv\` has their
  permissions and owners.
- Check the backup in this folder with \`sha256sum -c SHA256SUMS\`, or on macOS
  \`shasum -a 256 -c SHA256SUMS\`. Files of root need sudo in front.
EOF
  if [[ -d $BACKUP_FOLDER/commands ]]; then
    printf '\n## Load these yourself\n\nrestore leaves the saved output of commands alone, such as database dumps:\n\n'
    for saved_output in "$BACKUP_FOLDER"/commands/*/*; do
      # Without files, the pattern itself is left.
      if [[ -f $saved_output ]]; then
        echo "- \`${saved_output#"$BACKUP_FOLDER"/}\`"
      fi
    done
  fi
  if [[ -n $MISSING_FROM_BACKUP ]]; then
    printf '\n## Not in this backup\n\n'
    printf '%s' "$MISSING_FROM_BACKUP" | sed 's/^/- /'
  fi
}
