# shellcheck shell=bash
#
# Reads Conventional Commits and release tags out of git.
#
# Loaded with "source" by scripts/next-version, scripts/release-notes and
# scripts/check-commits, so the version number, the release notes and the
# commit check all follow the same rules. Written for Bash 3.2 and up.

# A Conventional Commits line: type(scope)!: description
# The groups in brackets are: 1 type, 2 (scope), 3 the "!", 4 description.
readonly CONVENTIONAL_LINE_PATTERN='^(feat|fix|perf|docs|style|refactor|test|build|ci|chore|revert)(\([A-Za-z0-9._/-]+\))?(!)?: ([^ ].*)$'

# The line in a commit body that explains a breaking change.
# Group 1 is the explanation.
readonly BREAKING_CHANGE_PATTERN='^BREAKING[ -]CHANGE: *(.+)$'

# A version number: three numbers and nothing else, so no 1.0.0-beta.
readonly VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'

# Print an error message and stop the script.
# Arguments: the message
# Prints:    "<script name>: <message>" on stderr
# Exits:     1, always
exit_with_error() {
  echo "$(basename "$0"): $*" >&2
  exit 1
}

# Stop unless the whole git history is here. In a shallow clone the last
# release tag is missing, and the version would come out wrong.
# Arguments: none
# Exits:     1 when the history is missing or cut off
require_full_history() {
  local is_shallow_clone
  is_shallow_clone="$(git rev-parse --is-shallow-repository)" ||
    exit_with_error "this isn't a git repo"
  if [[ $is_shallow_clone == true ]]; then
    exit_with_error "part of the history is missing: run git fetch --unshallow --tags"
  fi
}

# Print the highest release version among some tags.
# Tags that aren't vX.Y.Z, such as "nightly", are ignored.
# Arguments: options for "git tag" that choose the tags to look at
# Prints:    the version without its "v", or nothing when there is none
highest_released_version() {
  local all_tags tag
  # Sorted by git as versions, highest first, so 0.10.0 comes before 0.9.0.
  all_tags="$(git tag --sort=-version:refname "$@")"
  while IFS= read -r tag; do
    if [[ $tag == v* && ${tag#v} =~ $VERSION_PATTERN ]]; then
      echo "${tag#v}"
      return 0
    fi
  done <<<"$all_tags"
}

# Print the version released before a commit. A tag on the commit itself
# doesn't count, so the answer is the same before and after it's released.
# Arguments: 1 the commit
# Prints:    the version without its "v", or nothing before the first release
version_released_before() {
  highest_released_version --merged "$1" --no-contains "$1"
}

# List the changes that a range of commits describes, newest commit first.
#
# dev is squashed into main, and GitHub then writes the subject of every
# squashed commit into the message as "* <subject>". So each "* " line in a
# message counts as a change, as well as the message's first line.
#
# Arguments: 1 the range, such as v0.1.0..HEAD
# Prints:    one "<type><tab><description>" line per change. A breaking
#            change gets an extra line with the type "breaking".
list_changes() {
  local commit_message
  # -z ends each message with a NUL character, since messages have newlines.
  while IFS= read -r -d '' commit_message; do
    # GitHub can write Windows line endings: take out the carriage returns.
    list_changes_in_message "${commit_message//$'\r'/}"
  done < <(git log -z --no-merges --format=%B "$1")
}

# List the changes that one commit message describes.
# Arguments: 1 the message
# Prints:    the same lines as list_changes
list_changes_in_message() {
  local line possible_subject scope description
  local is_first_line=true
  while IFS= read -r line; do
    # Only the first line and "* " lines can be a commit's subject. Other
    # lines are plain text, even when they look like "fix: something".
    possible_subject=""
    if [[ $is_first_line == true ]]; then
      possible_subject="$line"
    elif [[ $line == "* "* ]]; then
      possible_subject="${line#\* }"
    fi
    is_first_line=false

    if [[ $possible_subject =~ $CONVENTIONAL_LINE_PATTERN ]]; then
      scope="${BASH_REMATCH[2]}"
      description="${BASH_REMATCH[4]}"
      # "(link)" becomes "link: " in front of the description.
      if [[ -n $scope ]]; then
        scope="${scope#(}"
        description="${scope%)}: $description"
      fi
      printf '%s\t%s\n' "${BASH_REMATCH[1]}" "$description"
      if [[ -n ${BASH_REMATCH[3]} ]]; then
        printf 'breaking\t%s\n' "$description"
      fi
    elif [[ $line =~ $BREAKING_CHANGE_PATTERN ]]; then
      printf 'breaking\t%s\n' "${BASH_REMATCH[1]}"
    fi
  done <<<"$1"
}
