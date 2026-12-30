# Reads dotyard.conf for the setup screen, and writes it only after a yes.
#
# Other commands make dotyard.conf, and match it to the installed tools, as soon as
# they start. The setup screen does that only after the user said yes, so that
# leaving the screen leaves the file as it was.

# true while the setup screen asks its questions. What would go in dotyard.conf then
# only counts for this run. A dry run never gets a yes, so there it stays true.
SETUP_WAITS_FOR_YES=false

# Reads everything the setup screen needs, without writing it. Also says that it is
# looking at the tools, because that takes seconds when there are many. Stops the run
# with exit code 1 when dotyard.conf can't be written later.
read_settings_without_writing() {
  SETUP_WAITS_FOR_YES=true
  # The setup screen shows only one line per tool. The details go to the log.
  QUIET=true
  load_settings
  # Without a repo or a terminal, setup only says what to do.
  if dotfiles_repo_is_there && has_terminal; then
    stop_when_config_cannot_be_written
    # Before looking at the tools: gum can be one of them.
    offer_to_install_gum
    print_on_terminal "Looking at your tools..."
  fi
  load_installed_packages
  match_config_to_installed_tools
}

# Stops the run with exit code 1 when dotyard.conf can't be written. This comes
# before the questions, so that nobody answers them for nothing.
stop_when_config_cannot_be_written() {
  local path_to_write="$CONFIG_DIR"
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  check_config_folder_is_outside_repo || exit 1
  if [[ -f $DOTYARD_CONFIG ]]; then
    # It can be a link. The file it leads to is replaced, so its folder counts too.
    find_real_file "$DOTYARD_CONFIG"
    path_to_write="$REAL_FILE_PATH"
    if [[ -w $path_to_write ]]; then
      path_to_write="$(dirname "$path_to_write")"
    fi
  fi
  # A folder that isn't there yet is made in the first one above it that is.
  while [[ ! -e $path_to_write && ! -L $path_to_write ]]; do
    path_to_write="$(dirname "$path_to_write")"
  done
  if [[ ! -w $path_to_write ]]; then
    log error "can't write $(shorten_home_path "$DOTYARD_CONFIG"), because $(shorten_home_path "$path_to_write") can't be changed; nothing changed"
    exit 1
  fi
}

# Writes what read_settings_without_writing left out. Called once the user said yes.
# Stops the run with exit code 1 when dotyard.conf can't be written.
write_settings_after_yes() {
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  SETUP_WAITS_FOR_YES=false
  if [[ ! -f $DOTYARD_CONFIG ]]; then
    write_first_config
  fi
  # The lists in memory are matched already. Start again from the ones in the file.
  read_machine_config_again || exit 1
  match_config_to_installed_tools "$INSTALLED_TOOL_NAMES"
}
