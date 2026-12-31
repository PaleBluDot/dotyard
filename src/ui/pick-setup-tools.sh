# Steps 1 and 2 of the setup screen: which tools, and which are required.
#
# Both steps change the lists in setup-screen.sh. With gum they show a list with
# checkboxes, and without it a numbered list.

# Says that a required tool can't be switched off here.
#   $1: the tool
explain_required_tool_stays() {
  print_on_terminal "  $1 is required here; dotyard unlink --force $1 removes it."
}

# Says that this screen can't make a tool not required.
#   $1: the tool
explain_tool_stays_required() {
  print_on_terminal "  $1 is already required; dotyard unlink --force $1 takes it off."
}

# Step 1: which tools to use on this machine.
# Exit code: 1 when the user cancelled.
pick_setup_tools() {
  show_list pick_setup_tools_with_gum pick_setup_tools_by_number
}

# Step 1 with gum. Afterwards it says what was switched, because gum can leave out the
# row under the cursor, see pick_many_with_gum.
# Exit code: gum's.
pick_setup_tools_with_gum() {
  local index row note checked_rows="" picked_rows switched_on="" switched_off=""
  local -a rows=()
  set_gum_name_width "${SETUP_TOOLS[@]}"
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    note=""
    if [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      note="required"
    fi
    row="$(print_gum_row "${SETUP_TOOLS[index]}" "${SETUP_STATE_TEXTS[index]}" "$note")"
    rows+=("$row")
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      checked_rows="${checked_rows:+$checked_rows,}$row"
    fi
  done

  picked_rows="$(pick_many_with_gum "Tools for this machine" "$checked_rows" "${rows[@]}")" || return $?
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if is_line_in_list "${rows[index]}" "$picked_rows"; then
      if [[ ${SETUP_IS_SELECTED[index]} != true ]]; then
        switched_on+="${switched_on:+, }${SETUP_TOOLS[index]}"
      fi
      SETUP_IS_SELECTED[index]=true
    elif [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      explain_required_tool_stays "${SETUP_TOOLS[index]}"
      SETUP_IS_SELECTED[index]=true
    else
      if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
        switched_off+="${switched_off:+, }${SETUP_TOOLS[index]}"
      fi
      SETUP_IS_SELECTED[index]=false
    fi
  done
  if [[ -n $switched_on ]]; then
    print_on_terminal "Switched on: $switched_on"
  elif [[ -z $switched_off ]]; then
    print_on_terminal "Nothing switched on (typing = filter)."
  fi
  if [[ -n $switched_off ]]; then
    print_on_terminal "Switched off: $switched_off"
  fi
}

# Shows the numbered list for step 1.
show_numbered_setup_tools() {
  local index mark tool
  print_on_terminal "Tools ([x] = used here, [R] = required here):"
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    tool="${SETUP_TOOLS[index]}"
    mark=" "
    if [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      mark="R"
    elif [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      mark="x"
    fi
    print_on_terminal "$(printf '  %2d) [%s] %-16s %s' "$((index + 1))" "$mark" "$tool" "${SETUP_STATE_TEXTS[index]}")"
  done
}

# Switches a tool on or off in step 1.
#   $1: its place in SETUP_TOOLS
switch_setup_tool() {
  local index="$1"
  if [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
    explain_required_tool_stays "${SETUP_TOOLS[index]}"
  elif [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
    SETUP_IS_SELECTED[index]=false
  else
    SETUP_IS_SELECTED[index]=true
  fi
}

# Step 1 without gum. Shows the list again after every answer, until the user
# only presses Enter.
# Exit code: 1 when the user wants to leave.
pick_setup_tools_by_number() {
  local index number
  while true; do
    show_numbered_setup_tools
    ask_for_answer "Enter = continue, q = leave, or numbers to switch on/off (a = all on): "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      return 0
    fi
    if [[ $TYPED_ANSWER == a || $TYPED_ANSWER == A ]]; then
      for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
        SETUP_IS_SELECTED[index]=true
      done
    elif read_picked_numbers "$TYPED_ANSWER" "${#SETUP_TOOLS[@]}"; then
      for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
        switch_setup_tool "$((number - 1))"
      done
    fi
    print_on_terminal ""
  done
}

# Step 2: which of the picked tools are required here. A tool that is required
# already stays that way: only unlink --force changes it.
# Exit code: 1 when the user cancelled.
pick_required_tools() {
  local index
  # The places in SETUP_TOOLS of the picked tools.
  local -a selected_indexes=()
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_IS_SELECTED[index]} == true ]]; then
      selected_indexes+=("$index")
    fi
  done
  if [[ ${#selected_indexes[@]} -eq 0 ]]; then
    return 0
  fi
  print_on_terminal ""
  show_list pick_required_tools_with_gum pick_required_tools_by_number "${selected_indexes[@]}"
}

# Step 2 with gum. Says what was picked, as step 1 does.
#   $@: the places in SETUP_TOOLS of the picked tools
# Exit code: gum's.
pick_required_tools_with_gum() {
  local index tool checked_rows="" picked_rows made_required=""
  local -a rows=()
  for index in "$@"; do
    tool="${SETUP_TOOLS[index]}"
    rows+=("$tool")
    if [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      checked_rows="${checked_rows:+$checked_rows,}$tool"
    fi
  done
  picked_rows="$(pick_many_with_gum "Required: which ones must always stay?" "$checked_rows" "${rows[@]}")" || return $?
  for index in "$@"; do
    tool="${SETUP_TOOLS[index]}"
    if is_line_in_list "$tool" "$picked_rows"; then
      if [[ ${SETUP_IS_REQUIRED[index]} != true ]]; then
        made_required+="${made_required:+, }$tool"
      fi
      SETUP_IS_REQUIRED[index]=true
    elif [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      explain_tool_stays_required "$tool"
    fi
  done
  print_on_terminal "Made required: ${made_required:-nothing}"
}

# Shows the numbered list for step 2.
#   $@: the places in SETUP_TOOLS of the picked tools
show_numbered_required_tools() {
  local index mark number=0
  print_on_terminal "Required here ([R] = unlink and this screen keep it):"
  for index in "$@"; do
    number=$((number + 1))
    mark=" "
    if [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
      mark="R"
    fi
    print_on_terminal "$(printf '  %2d) [%s] %s' "$number" "$mark" "${SETUP_TOOLS[index]}")"
  done
}

# Step 2 without gum. Shows the list again after every answer, until the user
# only presses Enter.
#   $@: the places in SETUP_TOOLS of the picked tools
# Exit code: 1 when the user wants to leave.
pick_required_tools_by_number() {
  local index number
  # How it was before this step.
  local -a was_required=("${SETUP_IS_REQUIRED[@]}")
  while true; do
    show_numbered_required_tools "$@"
    ask_for_answer "Enter = continue, q = leave, or numbers to switch required on/off: "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      return 0
    fi
    if read_picked_numbers "$TYPED_ANSWER" "$#"; then
      for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
        # ${!number} is the argument with that number: $1, $2, ...
        index="${!number}"
        if [[ ${was_required[index]} == true ]]; then
          explain_tool_stays_required "${SETUP_TOOLS[index]}"
        elif [[ ${SETUP_IS_REQUIRED[index]} == true ]]; then
          SETUP_IS_REQUIRED[index]=false
        else
          SETUP_IS_REQUIRED[index]=true
        fi
      done
    fi
    print_on_terminal ""
  done
}
