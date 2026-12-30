# The info command: shows the version, the platform, where every file is, and the
# environment variables dotyard reads.
#
# It only prints. It writes no file and asks the network nothing.

# Prints one line of a section.
#   $1: what it is
#   $2: the value
print_info_line() {
  printf '  %-16s %s\n' "$1:" "$2"
}

# Prints the line for a file or folder, and says so when it isn't there.
#   $1: what it is
#   $2: the path. Empty when dotyard didn't find one.
print_info_path() {
  local label="$1" path="$2" shown_path
  if [[ -z $path ]]; then
    print_info_line "$label" "not found"
    return 0
  fi
  shown_path="$(shorten_home_path "$path")"
  if [[ ! -e $path ]]; then
    shown_path+="  (not there)"
  fi
  print_info_line "$label" "$shown_path"
}

# Prints the version of a git clone: its newest tag, with the number of commits
# after it. Without tags it is the commit. "unknown" when git can't tell.
#   $1: the folder of the clone
print_clone_version() {
  git -C "$1" describe --tags --always 2>/dev/null || echo "unknown"
}

# Prints how dotyard was installed: clone, release, package or single-file, as
# print_installation_kind explains.
print_install_method() {
  if [[ $RUNNING_FROM_FILE == true ]]; then
    print_installation_kind
  else
    echo "not installed (piped into bash)"
  fi
}

# Prints the package managers on this machine that dotyard can use, with a
# space between, or "none".
print_found_package_managers() {
  local package_manager found_managers=""
  for package_manager in pacman yay apt dnf brew winget; do
    if command -v "$package_manager" >/dev/null 2>&1; then
      found_managers+="${found_managers:+ }$package_manager"
    fi
  done
  echo "${found_managers:-none}"
}

# Prints the folder with the manifests that ship with dotyard, or nothing when
# they aren't there. info only shows that, so the error message is left out.
print_shipped_manifests_path() {
  local shipped_files_folder
  shipped_files_folder="$(print_shipped_files_folder 2>/dev/null)" || return 0
  echo "$shipped_files_folder/manifests"
}

# Prints the path of the log: the log_file setting, or the default.
print_log_path() {
  local log_path
  log_path="$(print_setting log_file)"
  # A ~ in the settings file is just a character. Make it the home folder.
  log_path="${log_path/#\~/$HOME}"
  echo "${log_path:-$LOG_DIR/dotyard.log}"
}

# Prints what is added to the name of a backed-up file: the backup_suffix
# setting, or the default.
print_backup_suffix() {
  local suffix
  suffix="$(print_setting backup_suffix)"
  echo "${suffix:-$BACKUP_SUFFIX}"
}

# Shows the environment variables dotyard reads, with their values.
show_environment_variables() {
  local name summary value
  while IFS='|' read -r name summary; do
    # ${!name} reads the variable whose name is in "name".
    value="${!name:-}"
    if [[ $name == DOTYARD_REPO ]]; then
      # find_dotfiles_repo may have changed DOTYARD_REPO itself by now.
      value="$REPO_FROM_ENVIRONMENT"
    fi
    if [[ -n $value ]]; then
      printf '  %s=%s\n' "$name" "$value"
    else
      printf '  %s  (not set)\n' "$name"
    fi
  done < <(print_environment_table)
}

# Shows dotyard itself, and the platform it runs on.
show_program_and_platform() {
  echo "dotyard"
  print_info_line "version" "$(print_dotyard_version)"
  print_info_line "installed as" "$(print_install_method)"
  print_info_path "program" "$SELF_FILE"
  print_info_path "manifests" "$(print_shipped_manifests_path)"

  printf '\nPlatform\n'
  print_info_line "system" "${DOTYARD_OS:-not supported}${DOTYARD_DISTRO:+, $DOTYARD_DISTRO}"
  print_info_line "platform names" "$PLATFORM_KEYS"
  print_info_line "managers found" "$(print_found_package_managers)"
  print_info_line "manager used" "${PKG_MANAGER:-none}"
  print_info_line "bash" "$BASH_VERSION"
}

# Shows where every file and folder is that dotyard uses.
show_file_locations() {
  printf '\nDotfiles\n'
  print_info_path "repo" "$DOTYARD_REPO"
  if [[ -n $DOTYARD_REPO ]]; then
    print_info_line "version" "$(print_clone_version "$DOTYARD_REPO")"
  fi
  print_info_path "tools" "$DOTYARD_TOOLS"
  print_info_path "hooks" "$HOOKS_DIR"

  printf '\nThis machine\n'
  print_info_path "settings" "$DOTYARD_CONFIG"
  print_info_path "dotyard.conf" "$DOTYARD_CONF_FILE"
  print_info_path "log" "$(print_log_path)"
  print_info_line "journal" "journalctl -t dotyard  (on Linux with systemd)"
  print_info_path "state" "$INSTALLED_TOOLS_FILE"
  print_info_line "backups" "next to the original, as <name>$(print_backup_suffix)"
  print_info_path "system backups" "$SYSTEM_BACKUP_DIR"
}

# Runs dotyard info.
# Exit code: 2 when it gets an argument.
cmd_info() {
  if [[ $# -gt 0 ]]; then
    log error "info takes no arguments (got: $*)"
    exit 2
  fi
  # Read here once. Below, print_setting runs inside $(...), a separate process:
  # each one would read the file again, and warn again when it can't be read.
  load_machine_config
  show_program_and_platform
  show_file_locations
  printf '\nEnvironment\n'
  show_environment_variables
}
