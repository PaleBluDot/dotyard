# Keeps dotyard.conf matching what is really installed.
#
# A tool installed or removed outside dotyard is added to dotyard.conf or taken
# off it. A tool with a hook is never added by itself, and neither is one that the
# user switched off, until the user picks it again. A file with the tools that
# were installed at the end of the last run shows what changed since then. Without
# it, a tool that the user added to dotyard.conf by hand would look like one that
# was removed, so nothing is taken off then.

# The tools that were installed at the end of the last run, one per line.
INSTALLED_TOOLS_FILE="$LOG_DIR/installed"

# The tools that the user switched off with setup or unlink, one per line. Their
# program can still be installed, when dotyard didn't install it.
SWITCHED_OFF_TOOLS_FILE="$LOG_DIR/switched-off"

# true once dotyard.conf was compared with what is installed. Without that, the
# file above isn't written: this run may not even have read the tools.
INSTALLED_TOOLS_KNOWN=false

# The tools that match_config_to_installed_tools found, one per line: the ones that
# are installed, and the ones in dotyard.conf that were removed outside dotyard.
# The setup screen uses them, so that it doesn't have to look again.
INSTALLED_TOOL_NAMES=""
REMOVED_TOOL_NAMES=""

# Prints the tools used on this machine that are installed now, one per line.
list_installed_tools() {
  local tool
  while IFS= read -r tool; do
    if tool_is_used_here "$tool" && tool_is_installed "$tool"; then
      echo "$tool"
    fi
  done < <(list_manifest_tools)
}

# Prints the tools in dotyard.conf that were removed outside dotyard, one per
# line. Names that aren't tools of this machine are left alone, and so are tools with
# only a hook.
#   $1: the tools installed now, one per line
list_tools_removed_outside_dotyard() {
  local installed_now="$1" installed_before tool
  # The first run here. dotyard.conf can come from another machine or a backup, and
  # its tools still have to be installed.
  if [[ ! -f $INSTALLED_TOOLS_FILE ]]; then
    return 0
  fi
  installed_before="$(<"$INSTALLED_TOOLS_FILE")"
  while IFS= read -r tool; do
    if [[ -z $tool ]] || ! tool_exists "$tool" || ! tool_is_used_here "$tool" ||
      is_line_in_list "$tool" "$installed_now"; then
      continue
    fi
    # Not installed now, and not at the end of the last run either: the user
    # added it by hand, and dotyard link will install it.
    if ! is_line_in_list "$tool" "$installed_before"; then
      continue
    fi
    # A tool with only a hook can be no program at all. A program with its name that
    # was here and is gone says nothing about it, and its hook has to keep running.
    if tool_field_equals "$tool" IS_ONLY_HOOK 1; then
      continue
    fi
    echo "$tool"
  done <<<"$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES"
}

# Prints the lines of a list that aren't in another list. Every line ends in a
# newline.
#   $1: the list, one per line
#   $2: the lines to leave out
print_lines_not_in_list() {
  local line
  while IFS= read -r line; do
    if [[ -n $line ]] && ! is_line_in_list "$line" "$2"; then
      printf '%s\n' "$line"
    fi
  done <<<"$1"
}

# Prints a list of tools without the ones that have a hook that runs here. Such a
# tool is never added to dotyard.conf by itself: its hook would then run although
# the user didn't pick the tool.
#   $1: the tools, one per line
leave_out_tools_with_hooks() {
  local tool
  while IFS= read -r tool; do
    if [[ -n $tool ]] && ! tool_has_hook "$tool"; then
      printf '%s\n' "$tool"
    fi
  done <<<"$1"
}

# Prints the tools that the user switched off, one per line.
list_switched_off_tools() {
  if [[ -r $SWITCHED_OFF_TOOLS_FILE ]]; then
    cat "$SWITCHED_OFF_TOOLS_FILE"
  fi
}

# Remembers whether the user switched a tool off. Called when a tool goes off
# dotyard.conf or in it. Not in a dry run.
#   $1: the tool
#   $2: true when it is switched off, false when the user picked it
remember_switched_off_tool() {
  local tool="$1" is_switched_off="$2" switched_off_tools
  switched_off_tools="$(list_switched_off_tools)"
  if is_line_in_list "$tool" "$switched_off_tools"; then
    if [[ $is_switched_off != true ]]; then
      write_tool_list_file "$SWITCHED_OFF_TOOLS_FILE" "$(print_list_without "$tool" "$switched_off_tools")"
    fi
  elif [[ $is_switched_off == true ]]; then
    write_tool_list_file "$SWITCHED_OFF_TOOLS_FILE" "${switched_off_tools:+$switched_off_tools$'\n'}$tool"
  fi
}

# Adds the installed tools without a hook to dotyard.conf, apart from the ones that
# the user switched off, and takes off the tools that were removed. Not the ones that link
# was told to install: a required tool would come back as one that isn't. Does nothing when
# the config files weren't read. While the setup screen waits for a yes, this counts
# for the run but isn't written.
#   $1: the installed tools, one per line. Without it, this looks for them.
# Sets: INSTALLED_TOOL_NAMES and REMOVED_TOOL_NAMES.
match_config_to_installed_tools() {
  if [[ $MACHINE_CONFIG_LOADED != true || $MANIFEST_LOADED != true ]]; then
    return 0
  fi
  if [[ ! -f $DOTYARD_CONFIG && $DRY_RUN != true && $SETUP_WAITS_FOR_YES != true ]]; then
    return 0
  fi
  # Only doctor gets here with mistakes in the file. A list with a mistake in it
  # says too little to compare, and couldn't be written either.
  if [[ -n $MACHINE_CONFIG_MISTAKES ]]; then
    return 0
  fi

  local installed_now removed_tools new_tools required_tools other_tools tool
  if [[ $# -gt 0 ]]; then
    installed_now="$1"
  else
    installed_now="$(list_installed_tools)"
  fi
  removed_tools="$(list_tools_removed_outside_dotyard "$installed_now")"
  if [[ $COMMAND_NAME == link ]]; then
    removed_tools="$(print_lines_not_in_list "$removed_tools" "$(printf '%s\n' "${COMMAND_ARGUMENTS[@]}")")"
  fi
  INSTALLED_TOOL_NAMES="$installed_now"
  REMOVED_TOOL_NAMES="$removed_tools"
  new_tools="$(print_lines_not_in_list "$installed_now" "$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES")"
  new_tools="$(print_lines_not_in_list "$new_tools" "$(list_switched_off_tools)")"
  new_tools="$(leave_out_tools_with_hooks "$new_tools")"
  # Looking at the tools takes seconds, and both lists are written as a whole. A line that
  # the user added in the meantime would be lost without reading the file again.
  if [[ $DRY_RUN != true && $SETUP_WAITS_FOR_YES != true && -n $new_tools$removed_tools ]]; then
    read_machine_config_again || return 0
    new_tools="$(print_lines_not_in_list "$new_tools" "$REQUIRED_TOOL_NAMES$OTHER_TOOL_NAMES")"
  fi
  # $(...) takes off the last newline, and the lists need it.
  required_tools="$(print_lines_not_in_list "$REQUIRED_TOOL_NAMES" "$removed_tools")"$'\n'
  other_tools="$(print_lines_not_in_list "$OTHER_TOOL_NAMES" "$removed_tools")"$'\n'
  other_tools+="$new_tools"$'\n'
  if [[ $SETUP_WAITS_FOR_YES == true ]]; then
    REQUIRED_TOOL_NAMES="$required_tools"
    OTHER_TOOL_NAMES="$other_tools"
    return 0
  fi
  INSTALLED_TOOLS_KNOWN=true
  # Not quoted on purpose: one word for each tool.
  for tool in $removed_tools; do
    forget_packages_that_are_gone "$tool"
  done

  if [[ -n $new_tools || -n $removed_tools ]]; then
    # In a message the tools go on one line.
    local shown_new_tools="${new_tools//$'\n'/ }" shown_removed_tools="${removed_tools//$'\n'/ }"
    if [[ $DRY_RUN == true ]]; then
      if [[ -n $new_tools ]]; then
        log info "dry run, dotyard.conf: would add (installed here): $shown_new_tools"
      fi
      if [[ -n $removed_tools ]]; then
        log info "dry run, dotyard.conf: would take off (not installed): $shown_removed_tools"
      fi
    else
      write_config_tool_lists "$required_tools" "$other_tools" || return 0
      if [[ -n $new_tools ]]; then
        log info "dotyard.conf: added (installed here): $shown_new_tools"
      fi
      if [[ -n $removed_tools ]]; then
        log info "dotyard.conf: took off (not installed any more): $shown_removed_tools"
      fi
    fi
    REQUIRED_TOOL_NAMES="$required_tools"
    OTHER_TOOL_NAMES="$other_tools"
  fi
  write_tool_list_file "$INSTALLED_TOOLS_FILE" "$installed_now"
}

# Saves the tools that are installed now, for the next run. Called at the end of
# a run that may have installed or removed something, so it looks again.
save_installed_tools() {
  local installed_now
  if [[ $DRY_RUN == true || $INSTALLED_TOOLS_KNOWN != true ]]; then
    return 0
  fi
  load_installed_packages
  # When looking fails, the list isn't complete, and the old one is better.
  installed_now="$(list_installed_tools)" || return 0
  write_tool_list_file "$INSTALLED_TOOLS_FILE" "$installed_now"
}

# Writes one of the two files with tools. Not in a dry run. A folder that can't be
# written is no reason to stop. It goes through a temporary file, so that a run that
# is stopped here leaves the old list whole.
#   $1: the full path of the file
#   $2: the tools, one per line
write_tool_list_file() {
  local list_file="$1" temporary_file
  if [[ $DRY_RUN == true ]] || ! mkdir -p "$LOG_DIR" 2>/dev/null; then
    return 0
  fi
  temporary_file="$(mktemp "$list_file.XXXXXX" 2>/dev/null)" || return 0
  if ! printf '%s\n' "$2" 2>/dev/null >"$temporary_file" ||
    ! mv -f "$temporary_file" "$list_file" 2>/dev/null; then
    rm -f "$temporary_file"
  fi
}
