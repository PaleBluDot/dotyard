# The checks that more than one [[section]] of a .conf file uses: a package name, a
# command name, a repo and a destination in the home folder.
#
# Every find_..._mistake function sets LINE_MISTAKE when something is wrong. How a
# section uses them is at the top of read-conf-file.sh.

# Every package manager that a file can name.
CONF_PACKAGE_MANAGERS="pacman yay paru apt dnf brew winget choco scoop mise npm cargo"

# Reports LINE_KEY as a key that its section can't have.
# Argument 1: the section in brackets. Argument 2: the keys it can have.
# Sets: LINE_MISTAKE.
set_unknown_key_mistake() {
  LINE_MISTAKE="unknown key $LINE_KEY in $1 (use one of: $2)"
}

# Looks for more than one word in LINE_VALUE, which is the name of a command. Sets
# LINE_MISTAKE when there is.
find_command_name_mistake() {
  if [[ $LINE_VALUE == *[[:space:]]* ]]; then
    LINE_MISTAKE="\"$LINE_VALUE\" isn't one command name"
  fi
}

# Looks for a mistake in the name of one package. It ends up on the command line of
# a package manager, often with sudo. So it may not look like an option, a file or a
# pattern, or mean anything else than "this package".
# Argument 1: the package manager. Argument 2: the name, one word.
# Sets: LINE_MISTAKE when the name is wrong. It never clears it, so that a good name
# can't hide the mistake of an earlier one: the caller has to start with it empty.
find_package_name_mistake() {
  local manager="$1" package_name="$2" name_without_options="$2"
  # In a variable, because Bash versions disagree on quotes after =~.
  local options_pattern='^([^][]+)\[[A-Za-z0-9._*=,/-]+\]$'
  # name or @scope/name, both with or without @version. A version starts with a
  # digit: npm reads one with a . in front as a folder, and it can't tell later
  # whether a tag such as @latest is installed.
  local npm_name_pattern='^(@[A-Za-z0-9._-]+/)?[A-Za-z0-9][A-Za-z0-9._-]*(@[0-9][A-Za-z0-9._+-]*)?$'
  # npm reads a name that ends in .tgz, .tar or .tar.gz as a file.
  local npm_file_pattern='\.([Tt][Gg][Zz]|[Tt][Aa][Rr](\.[Gg][Zz])?)$'
  # Only mise has options after a name: github:owner/repo[bin=name].
  if [[ $manager == mise && $package_name =~ $options_pattern ]]; then
    name_without_options="${BASH_REMATCH[1]}"
  fi

  case "$name_without_options" in
    -) LINE_MISTAKE="- can't be used together with package names" ;;
    # apt reads name- as: remove this package.
    -* | *-) LINE_MISTAKE="a package name can't start or end with a dash: $package_name" ;;
    *[*?[]*) LINE_MISTAKE="a package name can't have *, ? or [ in it: $package_name" ;;
    aur/*) LINE_MISTAKE="put AUR packages under yay or paru, without aur/" ;;
    # Other characters can have a meaning too: for apt, standard^ is a whole group.
    *[!A-Za-z0-9@/._+:-]*)
      LINE_MISTAKE="a package name can only have letters, digits and @ / . _ + : - in it: $package_name"
      ;;
  esac
  if [[ -n $LINE_MISTAKE ]]; then
    return 0
  fi

  case "$manager" in
    # These have plain names. With an @ or a slash it is a group, a path, a version
    # or a web address, and some of them would install that.
    pacman | yay | paru | apt | dnf | winget | choco | cargo)
      case "$package_name" in
        *@* | */* | *.deb | *.rpm)
          LINE_MISTAKE="$manager needs the name of a package, not a group, a path, a version or a web address: $package_name"
          ;;
      esac
      ;;
    # Here names such as my-tap/tools/fd and python@3.12 are normal.
    brew | scoop)
      case "$package_name" in
        *://* | .* | /*)
          LINE_MISTAKE="$manager needs the name of a package, not a path or a web address: $package_name"
          ;;
      esac
      ;;
    # npm also takes a folder, a file and a git address such as owner/repo, and runs
    # the scripts in it.
    npm)
      if [[ ! $package_name =~ $npm_name_pattern || $package_name =~ $npm_file_pattern ]]; then
        LINE_MISTAKE="npm needs name or @scope/name, with or without @version (such as @1.2), not a path, a file, a tag or a git address: $package_name"
      fi
      ;;
  esac
}

# Looks for a wrong repo in LINE_KEY, for a section with a repo on each line. Sets
# LINE_MISTAKE when it is wrong.
find_clone_repo_mistake() {
  # In a variable, because Bash versions disagree on quotes after =~.
  local owner_and_repo_pattern='^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'
  if [[ ! $LINE_KEY =~ $owner_and_repo_pattern && $LINE_KEY != *://?* && $LINE_KEY != git@?* ]]; then
    LINE_MISTAKE="\"$LINE_KEY\" must be owner/repo or a full URL"
  fi
}

# Looks for a wrong destination of a link or a clone in LINE_VALUE. dotyard can
# replace or remove what is there, so it has to be clear which path that is, and it
# can never be a folder that holds everything of the user. Sets LINE_MISTAKE when
# it is wrong.
find_destination_mistake() {
  # shellcheck disable=SC2016  # the plain text $HOME, not its value
  case "$LINE_VALUE" in
    "~/"* | '$HOME/'* | /*) ;;
    *)
      LINE_MISTAKE="\"$LINE_VALUE\" must start with ~/, \$HOME/ or /"
      return 0
      ;;
  esac
  expand_home_folder "$LINE_VALUE"
  # Without a / at the end, because ~/.config/ is the same folder.
  case "${FULL_PATH%/}" in
    "$HOME" | "$HOME/.config")
      LINE_MISTAKE="\"$LINE_VALUE\" is your home folder or ~/.config itself"
      return 0
      ;;
  esac
  case "$FULL_PATH/" in
    *//* | */./* | */../*) LINE_MISTAKE="\"$LINE_VALUE\" can't have //, . or .. in it, or a / at the end" ;;
  esac
}

# Fills in the home folder in path $1. Only a ~ or $HOME at the start, as text,
# is replaced. Any other $ stays as it is.
# Sets: FULL_PATH.
expand_home_folder() {
  FULL_PATH="$1"
  # shellcheck disable=SC2016  # the plain text $HOME, not its value
  case "$FULL_PATH" in
    "~" | "~/"*) FULL_PATH="$HOME${FULL_PATH#"~"}" ;;
    '$HOME' | '$HOME/'*) FULL_PATH="$HOME${FULL_PATH#'$HOME'}" ;;
  esac
}
