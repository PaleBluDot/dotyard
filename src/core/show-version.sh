# Finds the version to show, and prints the title line with it.
#
# For now this is the version of the dotfiles repo: its newest git tag.
# DOTYARD_VERSION, set in global-settings.sh, isn't shown yet.

# Prints the newest release tag of the dotfiles repo, such as v2.1.7. Without a
# clone it asks the repo's URL. Prints "unknown" when neither works.
print_dotfiles_version() {
  local newest_tag="" remote_tags
  if ! command -v git >/dev/null 2>&1; then
    echo "unknown"
    return 0
  fi
  if [[ -n ${DOTYARD_REPO:-} ]]; then
    newest_tag="$(git -C "$DOTYARD_REPO" describe --tags --abbrev=0 2>/dev/null)" || newest_tag=""
  fi
  if [[ -z $newest_tag ]]; then
    # One line per tag, the newest version first: "<commit>	refs/tags/v2.1.7".
    # The list isn't piped into head: head stops reading after the first line,
    # git then fails because nobody reads the rest, and the version was lost.
    remote_tags="$(git ls-remote --tags --refs --sort=-v:refname "${DOTYARD_REPO_URL:-$DEFAULT_REPO_URL}" 'v*' 2>/dev/null)" || remote_tags=""
    # Keep the first line, then only what comes after refs/tags/.
    newest_tag="${remote_tags%%$'\n'*}"
    newest_tag="${newest_tag##*refs/tags/}"
  fi
  echo "${newest_tag:-unknown}"
}

# Prints the line with the version that help, status and doctor start with, and
# an empty line.
print_version_title() {
  printf 'dotyard %s\n\n' "$(print_dotfiles_version)"
}
