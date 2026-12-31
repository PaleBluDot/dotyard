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
  local name joined_names="" shown_count=$# left_out=""
  if note_is_too_long "$#"; then
    shown_count=$MAX_NAMES_IN_NOTE
    left_out=" and $(($# - shown_count)) more"
  fi
  for name in "${@:1:shown_count}"; do
    joined_names="${joined_names:+$joined_names, }$name"
  done
  echo "$joined_names$left_out"
}

# ─── Packages installed by hand ─────────────────────────────────────────

# Prints the packages the user installed by hand, one per line. Packages that were
# only installed because another one needs them are left out.
#   $1: the package manager
list_hand_installed_packages() {
  case "$1" in
    # t leaves out what another installed package needs or can use.
    pacman) pacman -Qqet ;;
    apt) list_hand_installed_apt_packages ;;
    dnf) dnf repoquery --userinstalled --qf '%{name}\n' ;;
    brew)
      brew leaves --installed-on-request
      # The apps, which brew leaves doesn't know. Only macOS has them.
      if [[ $DOTYARD_OS == macos ]]; then
        brew list --cask -1
      fi
      ;;
  esac 2>/dev/null
}

# Prints the packages that apt has as installed by hand, without the ones that the
# installer of Debian or Ubuntu put there. apt can't tell those apart, so this
# leaves out what another installed package depends on or recommends, what belongs
# to the basic system, and kernels, metapackages and the boot loader.
# Exit code: not 0 when apt-mark or dpkg-query fails.
list_hand_installed_apt_packages() {
  local manual_packages
  manual_packages="$(apt-mark showmanual)" || return 1
  # awk first gets the names from apt-mark, one per line, and then a line with five
  # parts for every package that dpkg knows.
  {
    printf '%s\n' "$manual_packages"
    dpkg-query -W -f='${db:Status-Status}\t${Package}\t${Priority}\t${Section}\t${Pre-Depends}, ${Depends}, ${Recommends}\n'
  } | awk -F '\t' '
    NF == 1 { manual_packages[++manual_count] = $1; next }
    # A package that was removed can still be in the list, with another status.
    $1 != "installed" { next }
    {
      # A section can have the part of the archive in front: universe/metapackages.
      if ($3 ~ /^(required|important|standard)$/ || $4 ~ /(^|\/)(kernel|metapackages)$/ || $2 ~ /^(grub|shim)/) {
        left_out[$2] = 1
      }
      # Such as: libc6 (>= 2.38), python3:any, default-mta | mail-transport-agent
      dependency_count = split($5, dependencies, /[,|]/)
      for (number = 1; number <= dependency_count; number++) {
        gsub(/\(.*\)| /, "", dependencies[number])
        sub(/:.*/, "", dependencies[number])
        left_out[dependencies[number]] = 1
      }
    }
    END {
      for (number = 1; number <= manual_count; number++) {
        # Only packages for another processor have it in their name: libc6:i386.
        name = manual_packages[number]
        sub(/:.*/, "", name)
        if (!(name in left_out)) print manual_packages[number]
      }
    }'
}

# Prints the packages of all tools on this machine, one per line.
list_packages_of_tools() {
  local tool package
  while IFS= read -r tool; do
    set_tool_package "$tool"
    # Not quoted on purpose: a tool can have several packages.
    for package in $TOOL_PACKAGE; do
      echo "$package"
    done
  done < <(list_manifest_tools)
}

# Notes the packages of one package manager that a reinstall would lose, with the
# line that keeps them.
#   $1: the package manager
#   $2: the packages of all tools and fonts, one per line
note_hand_installed_packages_of() {
  local manager="$1" known_packages="$2" listed_packages hand_installed_packages package where_to_put_it
  local -a unknown_packages=()
  listed_packages="$(print_extra_packages "$manager")"
  known_packages+=$'\n'"$listed_packages"
  # pacman also lists the packages from the AUR.
  if [[ $manager == pacman ]]; then
    known_packages+=$'\n'"$(print_extra_packages yay)"$'\n'"$(print_extra_packages paru)"
  fi
  # One package per line, for is_line_in_list.
  known_packages="${known_packages// /$'\n'}"
  # The same package can be written with its processor: jq:amd64 is jq.
  known_packages="$(sed 's/:.*//' <<<"$known_packages")"
  # Without an answer from the package manager there is nothing to note.
  hand_installed_packages="$(list_hand_installed_packages "$manager")" || return 0
  while IFS= read -r package; do
    if [[ -n $package ]] && ! is_line_in_list "${package%%:*}" "$known_packages"; then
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
    # A package manager can have only one line: a second one is a mistake that
    # stops link. So the new line has the listed packages too.
    where_to_put_it="put this line under [[packages]]"
    if [[ -n $listed_packages ]]; then
      where_to_put_it="replace the $manager line under [[packages]] with this one"
    fi
    log info "to get them back after a reinstall, $where_to_put_it in $(shorten_home_path "$DOTYARD_CONFIG"):"
    # Without [INFO] in front, so that the whole line can be copied.
    print_result "$manager = ${listed_packages:+$listed_packages }${unknown_packages[*]}"
  fi
}

# Notes the packages installed by hand that belong to no tool or font and aren't in
# [[packages]]. Not when the tools or dotyard.conf can't be read: every package would
# look unknown then.
note_hand_installed_packages() {
  if [[ $MANIFEST_IS_VALID != true || -n $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi
  # Only the system's own package manager. link doesn't install with another one that
  # can be there too, such as brew on Linux.
  note_hand_installed_packages_of "$PKG_MANAGER" "$(list_packages_of_tools; list_packages_of_fonts)"
}

# ─── Ignored files without a backup ─────────────────────────────────────

# Prints the full paths that backup.conf lists for this machine, one per line.
# Nothing without a backup.conf.
# Exit code: 1 when backup.conf has a mistake in it or can't be read.
list_paths_in_backup_conf() {
  local tool path
  if [[ ! -f $(print_backup_list_path) ]]; then
    return 0
  fi
  if [[ ! -r $(print_backup_list_path) ]] || ! read_backup_list_file; then
    return 1
  fi
  while IFS="$CONF_SEPARATOR" read -r tool path; do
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
  local backed_up_paths real_repo ignored_path last_folder="" backup_list shown_path example_path=""
  local -a unprotected_paths=()
  if [[ -z $DOTYARD_REPO || ! -d $DOTYARD_REPO ]] || ! command -v git >/dev/null 2>&1; then
    return 0
  fi
  if ! backed_up_paths="$(list_paths_in_backup_conf)"; then
    log warn "backup.conf has a mistake in it or can't be read, so dotyard can't tell which ignored files have a backup; correct $(shorten_home_path "$(print_backup_list_path)")"
    return 0
  fi
  # The paths in backed_up_paths have their links followed, so this one too.
  real_repo="$(resolve_symlinks "$DOTYARD_REPO")"
  # -z: a zero byte after each path, because a name can have any other character.
  while IFS= read -r -d '' ignored_path; do
    # No path is empty: this is the sign that git failed, see the end of the loop.
    if [[ -z $ignored_path ]]; then
      log warn "git can't list the ignored files in $(shorten_home_path "$DOTYARD_REPO"), so dotyard can't tell which of them have a backup"
      return 0
    fi
    # git can print a folder and then also what is in it. The folder is enough.
    if [[ -n $last_folder && $ignored_path == "$last_folder"* ]]; then
      continue
    fi
    # git puts a slash after a folder.
    if [[ $ignored_path == */ ]]; then
      last_folder="$ignored_path"
    fi
    ignored_path="${ignored_path%/}"
    if ! path_is_covered_by_list "$real_repo/$ignored_path" "$backed_up_paths"; then
      # A control character in a name, such as a line break or a color code, could
      # change what the terminal shows.
      shown_path="${ignored_path//[[:cntrl:]]/?}"
      unprotected_paths+=("$shown_path")
      # The example below has to be the real path, so only a name without them.
      if [[ -z $example_path && $shown_path == "$ignored_path" ]]; then
        example_path="$ignored_path"
      fi
    fi
  done < <(safe_git -C "$DOTYARD_REPO" ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null || printf '\0')
  if [[ ${#unprotected_paths[@]} -eq 0 ]]; then
    return 0
  fi

  log info "ignored by git in the dotfiles repo and not in backup.conf, so a reinstall would lose them: ${#unprotected_paths[@]} ($(join_names_for_note "${unprotected_paths[@]}"))"
  if note_is_too_long "${#unprotected_paths[@]}"; then
    log info "to see them all: dotyard doctor -v"
  fi
  if [[ -z $example_path ]]; then
    return 0
  fi
  backup_list="$(print_backup_list_path)"
  if [[ -f $backup_list ]]; then
    log info "to back one up, add a line such as this one to $(shorten_home_path "$backup_list"), under a [[section]] for this machine:"
  else
    log info "to back one up, make $(shorten_home_path "$backup_list") with lines such as these, under a [[section]] for this machine:"
    print_result "[[dotfiles]]"
  fi
  print_result "path = $(shorten_home_path "$real_repo/$example_path")"
}
