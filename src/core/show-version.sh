# Finds the version to show, and prints the title line with it.
#
# For now the version is the newest git tag of the dotfiles repo, as before.
# DOTYARD_VERSION, set in global-settings.sh, isn't shown yet.

# The release this repo is at: the latest git tag, which the release
# workflow creates for each version (e.g. v2.1.7). No version is written in
# the script. Without a clone (curl | bash before cloning), the newest tag
# on GitHub; offline, "unknown".
print_dotfiles_version() {
  local tag=""
  if ! command -v git >/dev/null 2>&1; then
    echo "unknown"
    return 0
  fi
  if [[ -n ${DOTYARD_REPO:-} ]]; then
    tag="$(git -C "$DOTYARD_REPO" describe --tags --abbrev=0 2>/dev/null)" || tag=""
  fi
  if [[ -z $tag ]]; then
    tag="$(git ls-remote --tags --refs --sort=-v:refname "${DOTYARD_REPO_URL:-$DEFAULT_REPO_URL}" 'v*' 2>/dev/null |
      head -n 1 | sed 's|.*refs/tags/||')" || tag=""
  fi
  echo "${tag:-unknown}"
}

# One line with the version, for help, status and doctor.
print_version_title() {
  printf 'dotyard %s\n\n' "$(print_dotfiles_version)"
}
