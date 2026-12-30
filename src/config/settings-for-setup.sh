# Reads dotyard.conf for the setup screen, without writing it.
#
# Other commands make dotyard.conf, and match it to the installed tools, as soon as
# they start. The setup screen does that only after the user said yes, so that
# leaving the screen leaves the file as it was.

# Reads everything the setup screen needs. What would be written to dotyard.conf
# is only remembered for this run.
read_settings_without_writing() {
  local dry_run_flag="$DRY_RUN" quiet_flag="$QUIET"
  # As in a dry run nothing is written. Quiet, because its "would write" messages
  # say nothing useful here.
  DRY_RUN=true
  QUIET=true
  load_settings
  load_pacman_packages
  match_config_to_installed_tools
  DRY_RUN="$dry_run_flag"
  QUIET="$quiet_flag"
  # Nothing was compared for real yet. Otherwise the end of the run would save the
  # list of installed tools, also when the user leaves the screen.
  INSTALLED_TOOLS_KNOWN=false
}

# Does for real what read_settings_without_writing left out. Called once the user
# said yes. Stops the run with exit code 1 when dotyard.conf can't be written.
write_settings_after_yes() {
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  # What was remembered isn't in the files, so read them again.
  MACHINE_CONFIG_LOADED=false
  load_remembered_packages
  load_settings
  match_config_to_installed_tools
}
