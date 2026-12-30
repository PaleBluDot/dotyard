# Doctor's notes about what a reinstall of the system would lose: packages that
# were installed by hand, and ignored files in the dotfiles repo without a backup.
#
# These are notes and not checks: they never make doctor fail, and nothing is
# changed.

# How many names a note shows. With --verbose it shows all of them.
readonly MAX_NAMES_IN_NOTE=10

# Says whether a note has to leave names out.
#   $1: how many names there are
note_is_too_long() {
  [[ $VERBOSE != true && $1 -gt $MAX_NAMES_IN_NOTE ]]
}

# Prints names for a note, with commas between: all of them, or the first ten and
# how many more there are.
#   $@: the names
join_names_for_note() {
  local name joined_names="" shown_count=0
  for name in "$@"; do
    if note_is_too_long "$#" && [[ $shown_count -eq $MAX_NAMES_IN_NOTE ]]; then
      joined_names+=" and $(($# - shown_count)) more"
      break
    fi
    joined_names="${joined_names:+$joined_names, }$name"
    shown_count=$((shown_count + 1))
  done
  echo "$joined_names"
}

# ─── Packages installed by hand ─────────────────────────────────────────

# Prints the packages the user installed by hand, one per line. Packages that were
# only installed because another one needs them are left out.
#   $1: the package manager
list_hand_installed_packages() {
  case "$1" in
    pacman) pacman -Qqe ;;
    apt) apt-mark showmanual ;;
    dnf) dnf repoquery --userinstalled --qf '%{name}\n' ;;
    brew) brew leaves --installed-on-request ;;
  esac 2>/dev/null
}

# Prints the packages of all tools on this machine, one per line.
list_packages_of_tools() {
  local tool package
  while IFS= read -r tool; do
    set_tool_package "$tool"
    # Not quoted on purpose: a tool can have several packages.
    for package in $TOOL_PACKAGE; do
      # aur/ only says where the package comes from.
      echo "${package#aur/}"
    done
  done < <(list_manifest_tools)
}

# Notes the packages of one package manager that a reinstall would lose, with the
# line that keeps them.
#   $1: the package manager
#   $2: the packages of all tools, one per line
note_hand_installed_packages_of() {
  local manager="$1" known_packages="$2" listed_packages hand_installed_packages package
  local -a unknown_packages=()
  listed_packages="$(list_extra_packages "$manager")"
  known_packages+=$'\n'"$listed_packages"
  # pacman also lists the packages from the AUR.
  if [[ $manager == pacman ]]; then
    known_packages+=$'\n'"$(list_extra_packages yay)"$'\n'"$(list_extra_packages paru)"
  fi
  # Without an answer from the package manager there is nothing to note.
  hand_installed_packages="$(list_hand_installed_packages "$manager")" || return 0
  while IFS= read -r package; do
    if [[ -n $package ]] && ! is_line_in_list "$package" "$known_packages"; then
      unknown_packages+=("$package")
    fi
  done <<<"$hand_installed_packages"
  if [[ ${#unknown_packages[@]} -eq 0 ]]; then
    return 0
  fi

  log info "$manager packages installed by hand that aren't in dotyard.conf: ${#unknown_packages[@]} ($(join_names_for_note "${unknown_packages[@]}"))"
  if note_is_too_long "${#unknown_packages[@]}"; then
    log info "to see them all, with the line for dotyard.conf: dotyard doctor -v"
  else
    # The packages that are listed already are in it too, because a package manager
    # can have only one line.
    listed_packages="${listed_packages//$'\n'/ }"
    log info "to get them back after a reinstall, put this line under [[packages]] in $(shorten_home_path "$DOTYARD_CONFIG"): $manager = ${listed_packages:+$listed_packages }${unknown_packages[*]}"
  fi
}

# Notes the packages installed by hand that belong to no tool and aren't in
# [[packages]]. Not when the tools or dotyard.conf can't be read: every package would
# look unknown then.
note_hand_installed_packages() {
  local manager packages_of_tools
  if [[ $MANIFEST_IS_VALID != true || -n $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  packages_of_tools="$(list_packages_of_tools)"
  for manager in pacman apt dnf brew; do
    # Linux can have brew next to its own package manager.
    if [[ $manager == "$PKG_MANAGER" || $manager == brew ]]; then
      note_hand_installed_packages_of "$manager" "$packages_of_tools"
    fi
  done
}

# ─── Ignored files without a backup ─────────────────────────────────────

# Prints the full paths that backup.conf lists for this machine, one per line.
# Nothing without a backup.conf. Call it inside $(...): read_backup_list_file stops
# the run when there is a mistake in the file.
# Exit code: 1 when backup.conf has a mistake in it.
list_paths_in_backup_conf() {
  local tool path
  if [[ ! -f $(print_backup_list_path) ]]; then
    return 0
  fi
  read_backup_list_file 2>/dev/null
  while IFS="$FIELD_SEPARATOR" read -r tool path; do
    if [[ -n $path ]] && ! is_line_in_list "$tool" "$TOOLS_FOR_OTHER_MACHINES"; then
      print_path_to_back_up "$path"
    fi
  done <<<"$LISTED_PATHS"
}

# Says whether a path, or a folder above it, is in a list.
#   $1: the full path
#   $2: the full paths in the list, one per line
path_is_covered_by_list() {
  local path="$1" listed_path
  while IFS= read -r listed_path; do
    # The slashes keep a folder such as cache-old from matching cache.
    if [[ -n $listed_path && "$path/" == "$listed_path/"* ]]; then
      return 0
    fi
  done <<<"$2"
  return 1
}

# Notes the files in the dotfiles repo that git ignores and backup.conf doesn't
# list: they are in no commit and in no backup. A folder that is ignored as a whole
# counts as one.
note_ignored_files_without_backup() {
  local backed_up_paths real_repo ignored_path
  local -a unprotected_paths=()
  if [[ -z $DOTYARD_REPO || ! -d $DOTYARD_REPO ]] || ! command -v git >/dev/null 2>&1; then
    return 0
  fi
  if ! backed_up_paths="$(list_paths_in_backup_conf)"; then
    log warn "backup.conf has a mistake in it, so dotyard can't tell which ignored files have a backup; correct $(shorten_home_path "$(print_backup_list_path)")"
    return 0
  fi
  # The paths in backed_up_paths have their links followed, so this one too.
  real_repo="$(resolve_symlinks "$DOTYARD_REPO")"
  # -z: a zero byte after each path, because a name can have any other character.
  while IFS= read -r -d '' ignored_path; do
    # git puts a slash after a folder.
    ignored_path="${ignored_path%/}"
    if ! path_is_covered_by_list "$real_repo/$ignored_path" "$backed_up_paths"; then
      unprotected_paths+=("$ignored_path")
    fi
  done < <(git -C "$DOTYARD_REPO" ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null)
  if [[ ${#unprotected_paths[@]} -eq 0 ]]; then
    return 0
  fi

  log info "ignored by git in the dotfiles repo and not in backup.conf, so a reinstall would lose them: ${#unprotected_paths[@]} ($(join_names_for_note "${unprotected_paths[@]}"))"
  if note_is_too_long "${#unprotected_paths[@]}"; then
    log info "to see them all: dotyard doctor -v"
  fi
  log info "to back one up, add it to $(shorten_home_path "$(print_backup_list_path)"), such as: path = $(shorten_home_path "$real_repo/${unprotected_paths[0]}")"
}
