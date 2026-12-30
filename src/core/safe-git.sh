# Runs git without the programs that a git config can name.
#
# The user's gitconfig can be a link into the dotfiles repo, and that repo can come
# from somebody else. git runs programs that its config names, so without this a
# dotyard doctor could run code from the repo. Every git call in dotyard goes through
# safe_git.
#
# It turns settings off one by one. Leaving the whole config out, with
# GIT_CONFIG_GLOBAL, would also leave out settings that git needs for a right answer:
# core.excludesFile, core.attributesFile and safe.directory.

# The hooks that git can run for the commands dotyard uses: clone, fetch, rebase, add
# and commit.
GIT_HOOKS_TO_TURN_OFF=(
  applypatch-msg pre-applypatch post-applypatch
  pre-commit prepare-commit-msg commit-msg post-commit
  pre-rebase post-rewrite post-checkout post-merge
  post-index-change reference-transaction pre-auto-gc
)

# Runs git with these turned off:
#   the pager             git only starts one on a terminal, but a config can ask for one
#                         for any command
#   core.fsmonitor        a program that tells git which files changed. Empty and not
#                         false: git before 2.36 would run a program named false
#   core.hooksPath        a folder with hooks. With /dev/null git finds none, also not
#                         the ones in the repo's own .git/hooks
#   hook.<event>.enabled  hooks that are written in the config itself. git 2.54 can have
#                         those, but only knows this setting from 2.55 on. An older git
#                         ignores it
#   log.showSignature     makes git log start gpg
#
# Commands that only read, such as ls-files and log, then start no program at all. Only
# use other ones to read after looking up what they can start: git diff and git status
# run filters. clone, fetch, rebase, add and commit still use the user's login helper,
# SSH command, filters, merge drivers and signing, because they don't work without them.
# docs/hooks.md tells the user.
#   $@: the arguments for git
# Exit code: git's.
safe_git() {
  local hook_name
  local -a safe_options=(--no-pager -c core.fsmonitor= -c core.hooksPath=/dev/null -c log.showSignature=false)
  for hook_name in "${GIT_HOOKS_TO_TURN_OFF[@]}"; do
    safe_options+=(-c "hook.$hook_name.enabled=false")
  done
  git "${safe_options[@]}" "$@"
}
