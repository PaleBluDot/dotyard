# Runs git without the programs that a git config can name.
#
# The user's gitconfig can be a link into the dotfiles repo, and that repo can come
# from somebody else. git runs programs that its config names, so without this a
# dotyard doctor could run code from the repo. Every git call in dotyard goes through
# safe_git.
#
# It turns settings off one by one. Leaving the whole config out, with
# GIT_CONFIG_GLOBAL, would also leave out settings that git needs for a right answer:
# core.excludesFile, core.attributesFile and safe.directory. git's tracing can't be
# turned off here: turn_off_git_tracing in main.sh does that.

# The settings for every git call, as name=value:
#   core.fsmonitor        a program that tells git which files changed. Empty and not
#                         false: git before 2.36 would run a program named false
#   core.hooksPath        a folder with hooks. With /dev/null git finds none, also not
#                         the ones in the repo's own .git/hooks
#   log.showSignature     makes git log start gpg
#   attr.tree, mailmap.blob
#                         read .gitattributes or .mailmap from an object in the repo. When
#                         git doesn't have that object, it asks a server for it, with a
#                         program from the config. attr.tree can also hide a filter, such
#                         as git-crypt, from archive
#   protocol.ext.allow    addresses that start with ext:: are commands
#   maintenance.auto      cleaning up after a fetch, which can run gc.recentObjectsHook.
#                         The user's own git still does it
#   core.alternateRefsCommand
#                         runs when the repo borrows objects from another one. The program
#                         true does nothing. git then only downloads a bit more
#   rebase.instructionFormat
#                         text that git puts in the list of steps of a rebase. With a line
#                         break in it, it can add a step that runs a command. Empty is
#                         git's own text
#   hook.<event>.enabled  hooks that are written in the config itself. git 2.54 can have
#                         those, but only knows this setting from 2.55 on. These are the
#                         hooks of clone, fetch, rebase, init, add and commit
# A git that doesn't know a setting ignores it.
SAFE_GIT_SETTINGS=(
  core.fsmonitor=
  core.hooksPath=/dev/null
  log.showSignature=false
  attr.tree=
  mailmap.blob=
  protocol.ext.allow=never
  maintenance.auto=false
  core.alternateRefsCommand=true
  rebase.instructionFormat=
  hook.applypatch-msg.enabled=false
  hook.pre-applypatch.enabled=false
  hook.post-applypatch.enabled=false
  hook.pre-commit.enabled=false
  hook.prepare-commit-msg.enabled=false
  hook.commit-msg.enabled=false
  hook.post-commit.enabled=false
  hook.pre-rebase.enabled=false
  hook.post-rewrite.enabled=false
  hook.post-checkout.enabled=false
  hook.post-index-change.enabled=false
  hook.reference-transaction.enabled=false
  hook.pre-auto-gc.enabled=false
)

# Runs git with the settings above, and without a pager: git only starts one on a
# terminal, but a config can ask for one for any command.
#
# Commands that only read, such as ls-files and log, then start no program from the
# config. Only use other ones to read after looking up what they can start: git diff and
# git status run filters. clone, fetch, rebase, init, add and commit still use the user's
# login helper, SSH command, filters, merge drivers and signing, because they don't work
# without them. docs/hooks.md tells the user.
#
# run_cmd shows this as git, so that the user can copy the command.
#   $@: the arguments for git
# Exit code: git's.
safe_git() {
  local setting
  local -a safe_options=(--no-pager)
  for setting in "${SAFE_GIT_SETTINGS[@]}"; do
    safe_options+=(-c "$setting")
  done
  git "${safe_options[@]}" "$@"
}

# Runs gh, which starts git itself, so the settings go along in the environment. git
# before 2.31 doesn't read them there. The ( ) keeps them out of the rest of the run.
# run_cmd shows this as gh.
#   $@: the arguments for gh
# Exit code: gh's.
safe_gh() (
  local setting setting_count=0
  for setting in "${SAFE_GIT_SETTINGS[@]}"; do
    export "GIT_CONFIG_KEY_$setting_count=${setting%%=*}"
    export "GIT_CONFIG_VALUE_$setting_count=${setting#*=}"
    setting_count=$((setting_count + 1))
  done
  export GIT_CONFIG_COUNT="$setting_count"
  gh "$@"
)

# Says whether git is there and works. A new Mac has a git that only offers to install the
# real one, so finding the program isn't enough.
#
# Without the user's config: with a mistake in it, git doesn't even give its version, and
# that doesn't mean that git is missing. git before 2.32 doesn't know GIT_CONFIG_GLOBAL, so
# the home folder is hidden too.
git_works() {
  GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME=/nonexistent XDG_CONFIG_HOME=/nonexistent \
    git --version >/dev/null 2>&1
}
