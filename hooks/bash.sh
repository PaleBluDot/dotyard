#!/usr/bin/env bash
#
# dotyard hook for bash. Runs after its links.
#
# A bash login shell reads only the first of ~/.bash_profile, ~/.bash_login
# and ~/.profile. manifests/bash.yml links ~/.profile, so a ~/.bash_profile
# left by the OS (Arch, Git for Windows) or by an old link would hide it.
# This hook moves ~/.bash_profile out of the way:
#
#   - Removed: a broken link into the dotfiles repo, or a file that only
#     loads ~/.bashrc or Homebrew (the stock files, nothing of yours).
#   - Kept as ~/.bash_profile.bak: anything else. A "next:" line says so.
#     --force removes it without that backup.
#   - Left alone: a working link into the dotfiles repo (your own choice),
#     and everything when ~/.profile isn't linked from the repo.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: all

set -euo pipefail

BASH_PROFILE="$HOME/.bash_profile"
DOTFILES_REPO="${DOTYARD_REPO:-}"
REPO_PROFILE="$DOTFILES_REPO/config/shell/profile"

# --dry-run: say what would happen, change nothing.
# --force: remove ~/.bash_profile without a backup.
dry_run=false
force=false
for argument in "$@"; do
  case "$argument" in
    --dry-run) dry_run=true ;;
    --force) force=true ;;
  esac
done

# True (exit 0) when ~/.bash_profile is a link to a path in the dotfiles repo.
is_link_into_repo() {
  local link_target physical_repo
  if [[ ! -L $BASH_PROFILE ]]; then
    return 1
  fi
  link_target="$(readlink "$BASH_PROFILE")"
  # The link may name the repo by its real path or through another link.
  physical_repo="$(cd -P "$DOTFILES_REPO" && pwd -P)"
  [[ $link_target == "$DOTFILES_REPO"/* || $link_target == "$physical_repo"/* ]]
}

# True (exit 0) when ~/.bash_profile is a file where every line is empty, a
# comment, loads ~/.bashrc, sets up Homebrew, or belongs to an "if" around it.
has_only_stock_lines() {
  local line
  if [[ -L $BASH_PROFILE || ! -f $BASH_PROFILE ]]; then
    return 1
  fi
  while IFS= read -r line || [[ -n $line ]]; do
    line="${line#"${line%%[![:space:]]*}"}" # without leading spaces
    if [[ -z $line || $line == '#'* || $line == *"brew shellenv"* ]] ||
      [[ $line =~ (\.|source)[[:space:]]+[\"\']?(~|\$HOME|\$\{HOME\})/\.bashrc ]] ||
      [[ $line =~ ^if[[:space:]].*/\.bashrc.*then$ ]] ||
      [[ $line =~ ^(then|fi|else)$ ]]; then
      continue
    fi
    return 1
  done <"$BASH_PROFILE"
}

# Deletes ~/.bash_profile.
remove_bash_profile() {
  if [[ $dry_run == true ]]; then
    echo "dry run, would run: rm -f ~/.bash_profile (it hides ~/.profile from bash login shells)"
    return 0
  fi
  rm -f "$BASH_PROFILE"
  echo "bash: removed ~/.bash_profile so login shells read ~/.profile (which loads ~/.bashrc)"
}

# Renames ~/.bash_profile to ~/.bash_profile.bak. Never overwrites a backup.
back_up_bash_profile() {
  if [[ -e $BASH_PROFILE.bak || -L $BASH_PROFILE.bak ]]; then
    echo "next: ~/.bash_profile hides ~/.profile, and ~/.bash_profile.bak is in the way; move what you need into config/shell/profile, delete both, then run: dotyard link bash"
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would run: mv ~/.bash_profile ~/.bash_profile.bak (it hides ~/.profile from bash login shells)"
    return 0
  fi
  mv "$BASH_PROFILE" "$BASH_PROFILE.bak"
  echo "bash: moved ~/.bash_profile to ~/.bash_profile.bak so login shells read ~/.profile"
  echo "next: ~/.bash_profile.bak had settings of its own; move what you need into config/shell/profile, then delete it"
}

# No ~/.bash_profile, not even a broken link: nothing hides ~/.profile.
if [[ ! -e $BASH_PROFILE && ! -L $BASH_PROFILE ]]; then
  exit 0
fi
# The repo has no profile to protect.
if [[ -z $DOTFILES_REPO || ! -f $REPO_PROFILE ]]; then
  exit 0
fi
# ~/.profile comes from somewhere else. A dry run goes on, because it may run
# before ~/.profile is linked.
if [[ $dry_run != true && ! $HOME/.profile -ef $REPO_PROFILE ]]; then
  exit 0
fi

if is_link_into_repo; then
  # -e follows the link: false means its file is gone.
  if [[ ! -e $BASH_PROFILE ]]; then
    remove_bash_profile
  fi
elif [[ $force == true ]] || has_only_stock_lines; then
  remove_bash_profile
else
  back_up_bash_profile
fi
