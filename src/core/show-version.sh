# Shows dotyard's own version, and compares versions.
#
# scripts/build puts the version of a release in DOTYARD_VERSION. A clone of the
# repo has no such version, so there git says which commit it is.

# Prints dotyard's version, such as 1.2.3. In a clone it is the newest release
# tag, and how far the clone is past it: 1.2.3-4-gabc1234. Prints 0.0.0-dev when
# there is no version.
print_dotyard_version() {
  local described_commit=""
  # Only ask git in a real clone of dotyard. Any other folder could be inside a
  # different repo, and git would then describe that one.
  if [[ $DOTYARD_VERSION == 0.0.0-dev && -f $DOTYARD_FOLDER/src/modules.list && -e $DOTYARD_FOLDER/.git ]]; then
    described_commit="$(git -C "$DOTYARD_FOLDER" describe --tags --match 'v[0-9]*' 2>/dev/null)" || described_commit=""
  fi
  # The tags start with a v, the version doesn't.
  described_commit="${described_commit#v}"
  echo "${described_commit:-$DOTYARD_VERSION}"
}

# Prints the line with the version that help, status and doctor start with, and
# an empty line.
print_version_title() {
  printf 'dotyard %s\n\n' "$(print_dotyard_version)"
}

# Says whether a version is newer than another one. Only the three numbers
# count: 1.2.3-4-gabc1234 is the same as 1.2.3.
#   $1: the version that may be newer
#   $2: the version to compare it with
is_newer_version() {
  local first_major first_minor first_patch second_major second_minor second_patch
  # ${1%%-*} is the part before the first dash.
  IFS=. read -r first_major first_minor first_patch <<<"${1%%-*}"
  IFS=. read -r second_major second_minor second_patch <<<"${2%%-*}"
  if [[ $first_major -ne $second_major ]]; then
    [[ $first_major -gt $second_major ]]
  elif [[ $first_minor -ne $second_minor ]]; then
    [[ $first_minor -gt $second_minor ]]
  else
    [[ $first_patch -gt $second_patch ]]
  fi
}
