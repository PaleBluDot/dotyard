# Installs or removes the package that belongs to one tool.
#
# This decides whether there is anything to do and reports how it went.
# package-manager.sh does the installing and removing.

# The packages that dotyard is about to install for tools, so that it can remember them: a
# line for each one, with the tool, the package manager and the package, and a space
# between. Empty for a package that isn't remembered, such as an extra one.
PACKAGES_TO_REMEMBER=""

# The lines of PACKAGES_TO_REMEMBER whose package was still missing just before the install
# command started. Set by set_packages_being_installed. Empty when no such command runs.
# Only these count as installed by dotyard. They are nowhere else, so after a kill or a
# power cut dotyard doesn't know about the packages, and unlink and wipe leave them.
PACKAGES_BEING_INSTALLED=""

# The packages that remove_tool_package kept because other packages need them, with commas
# between.
PACKAGES_KEPT_FOR_OTHERS=""

# The packages of the required tools, with a space between. Only wipe fills it in: these
# stay, also when dotyard installed one for another tool.
REQUIRED_PACKAGES=""

# The tools that got a package from install-packages-together.sh in this run, with a
# space before each. In a dry run: the ones that would.
TOOLS_WITH_NEW_PACKAGES=""

# Installs a tool's package when the tool isn't installed yet.
#   $1: the tool
# Exit code: 1 when it failed.
install_tool_package() {
  local tool="$1" location absent_packages
  if list_has_word "$TOOLS_WITH_NEW_PACKAGES" "$tool"; then
    SOMETHING_CHANGED=true
    if [[ $DRY_RUN == true ]]; then
      return 0
    fi
    # When one of its packages is still missing, the steps below install that one.
    if location="$(print_tool_location "$tool")"; then
      set_tool_package "$tool"
      report_tool_installed "$tool" "$TOOL_PACKAGE" "$location"
      return 0
    fi
  fi
  if location="$(print_tool_location "$tool")"; then
    report_tool_already_installed "$tool" "$location"
    return 0
  fi
  # When all of it is gone, the package manager is chosen again.
  forget_packages_that_are_gone "$tool"
  set_tool_package "$tool"
  if [[ -z $TOOL_PACKAGE ]]; then
    report_nothing_to_install "$tool"
    return 0
  fi
  check_package_names "$tool" || return 1
  if [[ $TOOL_PACKAGE_MANAGER == pacman ]]; then
    absent_packages="$(join_packages_not_in_pacman_repos "$TOOL_PACKAGE")"
    if [[ -n $absent_packages ]]; then
      use_listed_aur_package "$tool" "$absent_packages" || return 1
    fi
  fi
  install_missing_package "$tool" "$TOOL_PACKAGE_MANAGER" "$TOOL_PACKAGE"
}

# Checks the names in TOOL_PACKAGE before they are installed. The ones in a
# manifest or in dotyard.conf were checked when that file was read. But without
# those, the package is the name of a folder or file in the dotfiles repo, and a
# name such as tool.rpm can mean a file instead of a package.
#   $1: the tool
# Exit code: 1 when a name is wrong, after saying so.
check_package_names() {
  local tool="$1"
  set_package_name_mistake
  if [[ -n $LINE_MISTAKE ]]; then
    log error "$tool: left out, because its name can't be used as a package: $LINE_MISTAKE"
    return 1
  fi
}

# Puts what is wrong with the names in TOOL_PACKAGE in LINE_MISTAKE. Empty when they
# are right.
set_package_name_mistake() {
  LINE_MISTAKE=""
  # find_package_mistake reads these two.
  LINE_KEY="$TOOL_PACKAGE_MANAGER"
  LINE_VALUE="$TOOL_PACKAGE"
  find_package_mistake
}

# Prints which packages of a tool pacman can't install here, with commas between.
# One that is installed already doesn't count.
#   $1: the packages, with spaces between
join_packages_not_in_pacman_repos() {
  local package absent_packages=""
  local -a packages
  # One array item per word, as in join_missing_packages.
  read -r -a packages <<<"$1"
  for package in "${packages[@]}"; do
    if ! print_one_package_version pacman "$package" >/dev/null && ! pacman_repos_have_package "$package"; then
      absent_packages="${absent_packages:+$absent_packages, }$package"
    fi
  done
  echo "$absent_packages"
}

# Changes TOOL_PACKAGE and TOOL_PACKAGE_MANAGER to what the tool's manifest or
# dotyard.conf names for yay or paru. Anybody can put a package in the AUR under
# any free name, and installing it runs its maker's code. So a name that is only
# listed for pacman, or that is only the name of a folder in the dotfiles repo, is
# never looked up there.
#   $1: the tool
#   $2: the packages that aren't in pacman's repos, for messages
# Exit code: 1 when no AUR package is named, or when yay and paru can't be used.
use_listed_aur_package() {
  local tool="$1" absent_packages="$2" manager aur_package_is_listed=false
  for manager in yay paru; do
    # A - means part of the system, so there is nothing to install.
    if ! set_listed_package "$tool" "$manager" || [[ $LISTED_PACKAGE == - ]]; then
      continue
    fi
    aur_package_is_listed=true
    if package_manager_works "$manager"; then
      log info "$tool: $absent_packages isn't in the system's packages; using $LISTED_PACKAGE from $manager"
      use_listed_package "$manager"
      return 0
    fi
  done
  if [[ $aur_package_is_listed == true ]]; then
    log error "$tool: can't install it: $absent_packages isn't in the system's packages, and there is no yay or paru that can be used here"
  else
    log error "$tool: can't install it: $absent_packages isn't in the system's packages. If you know an AUR package that you trust, name it in $(shorten_home_path "$DOTYARD_CONFIG"), in a section [[$tool.package]] with the line: yay = <package>"
  fi
  return 1
}

# Says that dotyard has installed a tool, where, and which version.
#   $1: the tool
#   $2: its package, or several with spaces between
#   $3: where it is, from print_tool_location
report_tool_installed() {
  log success "$1: installed $2: $3 ($(print_installed_version "$1"))"
}

# Says that a tool is installed, where, and which version.
#   $1: the tool
#   $2: where it is, from print_tool_location
report_tool_already_installed() {
  local tool="$1" location="$2"
  # The quiet screens don't show this message, so don't look up the version for
  # it: some tools have to be started for that, which can take a second.
  if [[ $QUIET == true && $VERBOSE != true ]]; then
    log unchanged "$tool: already installed: $location"
  else
    log unchanged "$tool: already installed: $location ($(print_installed_version "$tool"))"
  fi
}

# Says that a tool is missing and that there is no package for it here.
# That is a next step for the user, unless the tool's hook takes care of it.
#   $1: the tool
report_nothing_to_install() {
  local tool="$1" tool_command_name
  if tool_has_hook "$tool"; then
    log debug "$tool: not installed yet; nothing to install here, its hook handles it"
    return 0
  fi
  tool_command_name="$(print_tool_command "$tool")"
  log warn "$tool: $tool_command_name isn't installed, and dotyard has no package for it on ${PLATFORM:-this platform}; $HOOK_HINT"
  NEXT_STEPS+="$tool: install $tool_command_name (dotyard has no package for it on ${PLATFORM:-this platform})"$'\n'
}

# Prints which of several packages aren't installed, with commas between.
#   $1: the package manager
#   $2: the packages, with spaces between
join_missing_packages() {
  local manager="$1" package missing_packages=""
  local -a packages
  # Not "for package in $2": a * in a name could then match files.
  read -r -a packages <<<"$2"
  for package in "${packages[@]}"; do
    if ! print_one_package_version "$manager" "$package" >/dev/null; then
      missing_packages="${missing_packages:+$missing_packages, }$package"
    fi
  done
  echo "$missing_packages"
}

# Installs a tool's package and checks that the tool is there afterwards.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
# Exit code: 1 when it failed.
install_missing_package() {
  local tool="$1" manager="$2" package="$3" location install_failed=false
  if [[ $package == *" "* ]]; then
    log info "$tool: not installed ($(join_missing_packages "$manager" "$package") missing), installing it"
  else
    log info "$tool: not installed, installing package $package"
  fi

  # With --verbose the package manager's output shows, between two lines.
  if [[ $VERBOSE == true ]]; then
    printf '\n%s\n' "$(print_separator_line "installing $tool ($manager)")"
  fi
  install_packages "$tool" "$manager" "$package" || install_failed=true
  if [[ $VERBOSE == true ]]; then
    printf '%s\n\n' "$(print_separator_line)"
  fi

  if [[ $install_failed == true ]]; then
    log error "$tool: installing $package failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  # Bash remembers where commands are. Forget that, to find the new one.
  hash -r
  if ! location="$(print_tool_location "$tool")"; then
    log error "$tool: $package installed, but $(print_tool_command "$tool") still isn't on PATH"
    return 1
  fi
  report_tool_installed "$tool" "$package" "$location"
}

# Installs the packages of a tool that aren't there yet, and remembers those. One
# that the user already had isn't remembered, so that unlink leaves it.
#   $1: the tool
#   $2: the package manager
#   $3: the package, or several with spaces between
# Exit code: 1 at the first one that failed.
install_packages() {
  local tool="$1" manager="$2" package
  local -a packages
  # One array item per word, as in join_missing_packages.
  read -r -a packages <<<"$3"
  for package in "${packages[@]}"; do
    if print_one_package_version "$manager" "$package" >/dev/null; then
      log debug "package $package: already installed"
      continue
    fi
    PACKAGES_TO_REMEMBER="$tool $manager $package"
    if ! run_package_manager install "$manager" "$package"; then
      forget_packages_being_installed
      return 1
    fi
    # Right away: the next one can fail, and this one is there already.
    if [[ $DRY_RUN != true ]]; then
      remember_new_packages
    fi
    forget_packages_being_installed
  done
}

# Fills PACKAGES_BEING_INSTALLED, right before the install command starts. Looks again
# which packages are missing: the user can have installed one during the question for the
# password or while apt refreshed its lists, and that one is the user's own.
set_packages_being_installed() {
  local tool manager package
  PACKAGES_BEING_INSTALLED=""
  while read -r tool manager package; do
    if [[ -n $package ]] && ! package_manager_has_package "$manager" "$package"; then
      PACKAGES_BEING_INSTALLED+="$tool $manager $package"$'\n'
    fi
  done <<<"$PACKAGES_TO_REMEMBER"
}

# Empties both lists, when the install command is done and what it installed is remembered.
forget_packages_being_installed() {
  PACKAGES_TO_REMEMBER=""
  PACKAGES_BEING_INSTALLED=""
}

# Remembers the packages in PACKAGES_BEING_INSTALLED that are there now. They were
# missing just before the command, so dotyard installed them.
# Adds their tools to TOOLS_WITH_NEW_PACKAGES.
remember_new_packages() {
  local tool manager package
  while read -r tool manager package; do
    if [[ -n $package ]] && package_manager_has_package "$manager" "$package"; then
      remember_package "$tool" "$manager" "$package"
      TOOLS_WITH_NEW_PACKAGES+=" $tool"
    fi
  done <<<"$PACKAGES_BEING_INSTALLED"
}

# When the run is stopped during an install: remembers what was installed in spite of it,
# and names those tools in WORK_IN_PROGRESS. apt, for one, first completes the packages that
# it is setting up. Changes nothing when no package is being installed.
remember_interrupted_package() {
  local tool rest installed_tools="" other_tools=""
  remember_new_packages
  # Bash remembers where commands are. Forget that, to find the new ones.
  hash -r
  while read -r tool rest; do
    # A tool with several packages has several lines.
    if [[ -z $tool ]] || list_has_word "${installed_tools//,/} ${other_tools//,/}" "$tool"; then
      continue
    fi
    if tool_is_installed "$tool"; then
      installed_tools+="${installed_tools:+, }$tool"
    else
      other_tools+="${other_tools:+, }$tool"
    fi
  done <<<"$PACKAGES_BEING_INSTALLED"
  if [[ -n $installed_tools ]]; then
    WORK_IN_PROGRESS="$installed_tools (installed, but not linked yet)${other_tools:+, the packages of $other_tools}"
  fi
}

# Prints the packages that unlink and wipe would remove for a tool, with spaces
# between: the ones that dotyard installed, that are still there and that aren't in
# [[packages]] or REQUIRED_PACKAGES too.
#   $1: the tool
join_packages_to_remove() {
  local manager package packages_to_remove=""
  while read -r manager package; do
    if [[ -n $package ]] && package_manager_has_package "$manager" "$package" &&
      ! package_is_in_extra_packages "$manager" "$package" && ! list_has_word "$REQUIRED_PACKAGES" "$package"; then
      packages_to_remove="${packages_to_remove:+$packages_to_remove }$package"
    fi
  done <<<"$(list_remembered_packages "$1")"
  echo "$packages_to_remove"
}

# Removes the packages that dotyard installed for a tool, without asking, each with
# the package manager that installed it. Any other package is the user's own, and
# stays. So does one that is in [[packages]] too, and one that other packages need: the
# package manager would remove those with it.
#   $1: the tool
# Sets: PACKAGES_KEPT_FOR_OTHERS.
# Exit code: 1 when it failed.
remove_tool_package() {
  local tool="$1" tool_command_name command_path remembered_line manager package a_package_was_removed=false
  local -a remembered_lines=()
  PACKAGES_KEPT_FOR_OTHERS=""
  tool_command_name="$(print_tool_command "$tool")"
  # All lines first: a package manager in the loop could read the rest of them.
  while IFS= read -r remembered_line; do
    remembered_lines+=("$remembered_line")
  done < <(list_remembered_packages "$tool")
  if [[ ${#remembered_lines[@]} -eq 0 ]]; then
    log info "$tool: dotyard didn't install a package for it, so there is none to remove"
    return 0
  fi

  for remembered_line in "${remembered_lines[@]}"; do
    manager="${remembered_line%% *}"
    package="${remembered_line#* }"
    if ! package_manager_has_package "$manager" "$package"; then
      log info "$tool: $manager doesn't have the package $package any more, or isn't here; left it alone"
      forget_package "$tool" "$manager" "$package"
    elif package_is_in_extra_packages "$manager" "$package"; then
      log info "$tool: kept the package $package, because it is in [[packages]] in dotyard.conf"
      # From now on it is only the user's own.
      forget_package "$tool" "$manager" "$package"
    elif list_has_word "$REQUIRED_PACKAGES" "$package"; then
      log info "$tool: kept the package $package, because a required tool uses it"
    elif ! set_packages_that_need "$manager" "$package"; then
      log error "$tool: can't find out what $manager would remove together with $package; left it alone"
      return 1
    elif [[ -n $PACKAGES_THAT_NEED_IT ]]; then
      # It stays remembered: once nothing needs it, unlink and wipe can remove it.
      log info "$tool: kept the package $package, because other packages need it: $PACKAGES_THAT_NEED_IT"
      PACKAGES_KEPT_FOR_OTHERS+="${PACKAGES_KEPT_FOR_OTHERS:+, }$package"
    else
      remove_remembered_package "$tool" "$manager" "$package" || return 1
      a_package_was_removed=true
    fi
  done

  if [[ $a_package_was_removed == true && $DRY_RUN != true ]]; then
    # Forget where commands were, or Bash still finds the removed one.
    hash -r
    # type -P only finds programs, not dotyard's own functions.
    if command_path="$(type -P "$tool_command_name")"; then
      log warn "$tool: $tool_command_name is still on PATH ($command_path); it may be installed another way too"
    fi
  fi
}

# Removes one package that dotyard installed, and forgets it.
#   $1: the tool
#   $2: the package manager
#   $3: the package
# Exit code: 1 when it failed.
remove_remembered_package() {
  local tool="$1" manager="$2" package="$3"
  if ! run_package_manager remove "$manager" "$package"; then
    log error "$tool: removing $package failed"
    return 1
  fi
  if [[ $DRY_RUN != true ]]; then
    forget_package "$tool" "$manager" "$package"
    log success "$tool: removed package $package"
  fi
}
