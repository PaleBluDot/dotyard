#!/usr/bin/env bash
#
# dotyard hook for cspell. Runs after its links.
#
# Only Homebrew packages cspell, so everywhere else this installs it with
# npm, in ~/.local. Its dictionaries are npm packages too: ~/.config/cspell/package.json
# lists the ones cspell.json imports, and npm puts them in node_modules next
# to it. That folder is inside your dotfiles repo when ~/.config/cspell links
# there, so add node_modules to the repo's .gitignore.
#
# Arguments from dotyard: --dry-run, --verbose, --force. Prints nothing when
# there is nothing to do; "next: ..." lines go to dotyard's Next steps.
#
# platforms: all
# dry-run: yes

set -euo pipefail

CSPELL_FOLDER="$HOME/.config/cspell"
# Holds the checksum of the package.json that was last installed.
INSTALLED_CHECKSUM_FILE="$CSPELL_FOLDER/node_modules/.dotyard-package-sha256"

# --dry-run: say what would happen, change nothing, never call sudo.
dry_run=false
for argument in "$@"; do
  if [[ $argument == --dry-run ]]; then
    dry_run=true
  fi
done

# Prints the SHA-256 checksum of file $1. macOS has shasum, not sha256sum.
print_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | cut -d' ' -f1
  else
    shasum -a 256 <"$1" | cut -d' ' -f1
  fi
}

# Installs cspell itself, when its command is missing. It goes into ~/.local,
# because npm's own folder for programs belongs to root on most Linux systems.
# On Windows that folder is already the user's, so npm's choice is kept.
install_cspell() {
  local -a install_command=(npm install -g --prefix "$HOME/.local" cspell)
  if command -v cspell >/dev/null 2>&1; then
    return 0
  fi
  if [[ ${DOTYARD_PLATFORM:-} == windows ]]; then
    install_command=(npm install -g cspell)
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would run: ${install_command[*]}"
    return 0
  fi
  echo "cspell: not installed, installing it: ${install_command[*]}"
  "${install_command[@]}"
}

# Installs the dictionaries, only when package.json changed since last time.
install_dictionaries() {
  local package_checksum
  if [[ ! -f $CSPELL_FOLDER/package.json ]]; then
    return 0
  fi
  package_checksum="$(print_sha256 "$CSPELL_FOLDER/package.json")"
  if [[ -f $INSTALLED_CHECKSUM_FILE && $(cat "$INSTALLED_CHECKSUM_FILE") == "$package_checksum" ]]; then
    return 0
  fi
  if [[ $dry_run == true ]]; then
    echo "dry run, would run: npm install in ~/.config/cspell (its dictionaries)"
    return 0
  fi
  echo "cspell: installing its dictionaries: npm install in ~/.config/cspell"
  (cd "$CSPELL_FOLDER" && npm install --no-fund --no-audit)
  # A package.json without dependencies leaves no node_modules behind.
  mkdir -p "$CSPELL_FOLDER/node_modules"
  printf '%s\n' "$package_checksum" >"$INSTALLED_CHECKSUM_FILE"
}

if ! command -v npm >/dev/null 2>&1; then
  echo "next: cspell needs npm: dotyard link npm, then dotyard link cspell"
  exit 0
fi
install_cspell
install_dictionaries
