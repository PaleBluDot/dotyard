# The step of the setup screen for the fonts: the question, its lines in the summary, and
# the work. Skipped on a machine without a desktop.
#
# The fonts are the ones in [[fonts]] of dotyard.conf. packages/install-fonts.sh installs
# and removes them.

# The fonts that many people use. They come first in the list.
COMMON_FONTS="FiraCode JetBrainsMono Monaspace Hack CascadiaCode Meslo"

# Every font, in the order of the list: the common ones, then the other ones that this
# machine uses, then the rest. Set by load_setup_fonts.
SETUP_FONTS=()

# How many of them the numbered list shows at first: the common and the used ones. Set by
# load_setup_fonts.
FIRST_FONT_COUNT=0

# The fonts in [[fonts]] before this step, and the ones that the user wants now, with
# spaces between. Set by pick_fonts.
FONTS_IN_CONFIG=""
PICKED_FONTS=""

# The fonts in each line of the summary, with commas between. Set by add_fonts_to_plan.
PLAN_FONTS_TO_INSTALL=""
PLAN_FONTS_TO_REMOVE=""     # dotyard installed them
PLAN_FONTS_TO_SAVE=""       # installed already, so only their name goes in dotyard.conf
PLAN_FONTS_TO_TAKE_OFF=""   # dotyard didn't install them, so only their name goes

# ─── The question ───────────────────────────────────────────────────────

# Sets SETUP_FONTS and FIRST_FONT_COUNT.
load_setup_fonts() {
  local font_name first_fonts="$COMMON_FONTS"
  # Not quoted on purpose, here and below: one word for each font.
  for font_name in $PICKED_FONTS; do
    if ! list_has_word "$first_fonts" "$font_name"; then
      first_fonts+=" $font_name"
    fi
  done
  SETUP_FONTS=()
  for font_name in $first_fonts; do
    SETUP_FONTS+=("$font_name")
  done
  FIRST_FONT_COUNT=${#SETUP_FONTS[@]}
  # The name is the first word of each line.
  while read -r font_name _; do
    if ! list_has_word "$first_fonts" "$font_name"; then
      SETUP_FONTS+=("$font_name")
    fi
  done <<<"$NERD_FONTS"
}

# Asks which fonts to use on this machine. Without a desktop there is no question, and
# nothing about the fonts changes.
# Sets: PICKED_FONTS, and WANTED_NERD_FONTS, so that the summary and a dry run use them.
# Exit code: 1 when the user cancelled.
pick_fonts() {
  FONTS_IN_CONFIG="$WANTED_NERD_FONTS"
  PICKED_FONTS="$WANTED_NERD_FONTS"
  if [[ -n $(print_reason_for_no_fonts) ]]; then
    return 0
  fi
  load_setup_fonts
  print_on_terminal ""
  show_list pick_fonts_with_gum pick_fonts_by_number || return 1
  WANTED_NERD_FONTS="$PICKED_FONTS"
}

# Asks for the fonts with gum. Afterwards it says what was picked, because gum can leave
# out the row under the cursor, see pick_many_with_gum.
# Exit code: gum's.
pick_fonts_with_gum() {
  local font_name checked_rows="" picked_rows earlier_fonts="$PICKED_FONTS"
  for font_name in $PICKED_FONTS; do
    checked_rows+="${checked_rows:+,}$font_name"
  done
  picked_rows="$(pick_many_with_gum "Fonts with icons (Nerd Fonts)" "$checked_rows" "${SETUP_FONTS[@]}")" || return $?
  PICKED_FONTS=""
  # The earlier ones first, so that the line in dotyard.conf keeps its order.
  for font_name in $earlier_fonts "${SETUP_FONTS[@]}"; do
    if is_line_in_list "$font_name" "$picked_rows" && ! list_has_word "$PICKED_FONTS" "$font_name"; then
      PICKED_FONTS+="${PICKED_FONTS:+ }$font_name"
    fi
  done
  if [[ -n $PICKED_FONTS ]]; then
    print_on_terminal "Fonts: ${PICKED_FONTS// /, }"
  else
    print_on_terminal "Fonts: none (typing = filter)"
  fi
}

# Shows the numbered list of fonts.
#   $1: how many fonts to show
show_numbered_fonts() {
  local index mark
  print_on_terminal "Fonts with icons, from Nerd Fonts ([x] = used here):"
  for ((index = 0; index < $1; index++)); do
    mark=" "
    if list_has_word "$PICKED_FONTS" "${SETUP_FONTS[index]}"; then
      mark="x"
    fi
    print_on_terminal "$(printf '  %2d) [%s] %s' "$((index + 1))" "$mark" "${SETUP_FONTS[index]}")"
  done
}

# Switches a font on or off in PICKED_FONTS.
#   $1: the font
switch_font() {
  local font_name other_fonts=""
  if ! list_has_word "$PICKED_FONTS" "$1"; then
    PICKED_FONTS+="${PICKED_FONTS:+ }$1"
    return 0
  fi
  for font_name in $PICKED_FONTS; do
    if [[ $font_name != "$1" ]]; then
      other_fonts+="${other_fonts:+ }$font_name"
    fi
  done
  PICKED_FONTS="$other_fonts"
}

# Asks for the fonts without gum. There are more than 70, so it starts with a short list.
# Shows the list again after every answer, until the user only presses Enter.
# Exit code: 1 when the user wants to leave.
pick_fonts_by_number() {
  local number shown_count="$FIRST_FONT_COUNT"
  while true; do
    show_numbered_fonts "$shown_count"
    ask_for_answer "Enter = continue, q = leave, m = more fonts, or numbers to switch on/off: "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      return 0
    fi
    if [[ $TYPED_ANSWER == m || $TYPED_ANSWER == M ]]; then
      shown_count=${#SETUP_FONTS[@]}
    elif read_picked_numbers "$TYPED_ANSWER" "$shown_count"; then
      for number in ${PICKED_NUMBERS[@]+"${PICKED_NUMBERS[@]}"}; do
        switch_font "${SETUP_FONTS[number - 1]}"
      done
    fi
    print_on_terminal ""
  done
}

# ─── The summary ────────────────────────────────────────────────────────

# Says whether installing a font needs root: for its package, or for xz, which unpacks a
# downloaded font.
#   $1: the font
font_needs_root() {
  package_manager_uses_root "$PKG_MANAGER" || return 1
  font_has_package_here "$1" || ! command -v xz >/dev/null 2>&1
}

# Puts the fonts in the lines of the summary where they belong. Also the ones that are in
# dotyard.conf already but not installed, and the ones that the user took out of the file.
add_fonts_to_plan() {
  local font_name manager remembered_fonts
  PLAN_FONTS_TO_INSTALL=""
  PLAN_FONTS_TO_REMOVE=""
  PLAN_FONTS_TO_SAVE=""
  PLAN_FONTS_TO_TAKE_OFF=""
  if [[ -n $(print_reason_for_no_fonts) ]]; then
    return 0
  fi
  load_installed_font_files
  for font_name in $PICKED_FONTS; do
    if ! font_is_installed "$font_name"; then
      PLAN_FONTS_TO_INSTALL+="${PLAN_FONTS_TO_INSTALL:+, }$font_name"
      if font_needs_root "$font_name"; then
        PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }font $font_name"
      fi
    elif ! list_has_word "$FONTS_IN_CONFIG" "$font_name"; then
      PLAN_FONTS_TO_SAVE+="${PLAN_FONTS_TO_SAVE:+, }$font_name"
    fi
  done
  remembered_fonts="$(list_remembered_fonts)"
  for font_name in $remembered_fonts; do
    if list_has_word "$PICKED_FONTS" "$font_name"; then
      continue
    fi
    PLAN_FONTS_TO_REMOVE+="${PLAN_FONTS_TO_REMOVE:+, }$font_name"
    # The first word is the package manager, or release for a downloaded font.
    read -r manager _ <<<"$(list_remembered_packages "$REMEMBERED_FONT_START$font_name")"
    if package_manager_uses_root "$manager"; then
      PLAN_NEEDS_ROOT+="${PLAN_NEEDS_ROOT:+, }font $font_name"
    fi
  done
  for font_name in $FONTS_IN_CONFIG; do
    if ! list_has_word "$PICKED_FONTS" "$font_name" && ! is_line_in_list "$font_name" "$remembered_fonts"; then
      PLAN_FONTS_TO_TAKE_OFF+="${PLAN_FONTS_TO_TAKE_OFF:+, }$font_name"
    fi
  done
}

# Prints the lines about the fonts in the summary.
print_font_plan() {
  print_setup_plan_tools "install fonts" "$PLAN_FONTS_TO_INSTALL"
  print_setup_plan_line "remove fonts" "$PLAN_FONTS_TO_REMOVE"
  print_setup_plan_line "add to your fonts" "$PLAN_FONTS_TO_SAVE${PLAN_FONTS_TO_SAVE:+ (installed already)}"
  print_setup_plan_line "take off your fonts" "$PLAN_FONTS_TO_TAKE_OFF${PLAN_FONTS_TO_TAKE_OFF:+ (not removed)}"
}

# ─── The work ───────────────────────────────────────────────────────────

# Saves the picked fonts in [[fonts]] of dotyard.conf, when they changed. This comes
# before the tools, so that Ctrl-C during the work doesn't lose them.
save_picked_fonts() {
  if [[ $PICKED_FONTS == "$FONTS_IN_CONFIG" ]]; then
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would save these fonts in dotyard.conf: ${PICKED_FONTS:-none}"
    return 0
  fi
  if [[ -n $PICKED_FONTS ]]; then
    set_conf_value "$DOTYARD_CONFIG" fonts nerd "$PICKED_FONTS" && read_machine_config_again && return 0
  else
    remove_conf_section "$DOTYARD_CONFIG" fonts && read_machine_config_again && return 0
  fi
  log error "couldn't save your fonts in $(shorten_home_path "$DOTYARD_CONFIG"), so they stay as they are"
  SETUP_FAILED=true
  PLAN_FONTS_TO_INSTALL=""
  PLAN_FONTS_TO_REMOVE=""
}

# Installs and removes the fonts in the summary, and shows how it went.
apply_picked_fonts() {
  local font_name failed_words
  if [[ -z $PLAN_FONTS_TO_INSTALL$PLAN_FONTS_TO_REMOVE ]]; then
    return 0
  fi
  if [[ $DRY_RUN != true && -n $PLAN_FONTS_TO_INSTALL ]]; then
    print_always "  Installing fonts, this can take a few minutes: $PLAN_FONTS_TO_INSTALL"
  fi
  install_fonts
  if [[ -n $FAILED_FONTS ]]; then
    remember_failed_tool "$FAILED_FONTS"
  fi
  # It is "font FiraCode, font Hack". Without the commas, each name is a word.
  failed_words="${FAILED_FONTS//,/}"
  for font_name in ${PLAN_FONTS_TO_INSTALL//,/}; do
    if list_has_word "$failed_words" "$font_name"; then
      continue
    fi
    SET_UP_TOOLS+="${SET_UP_TOOLS:+, }font $font_name"
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: install font $font_name"
    else
      print_always "  font $font_name: installed"
    fi
  done
  load_installed_font_files
  for font_name in ${PLAN_FONTS_TO_REMOVE//,/}; do
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: remove font $font_name"
    elif list_has_word "$failed_words" "$font_name"; then
      continue
    elif font_is_installed "$font_name"; then
      # Its package is in [[packages]] too, or something else needs it.
      print_always "  font $font_name: off your list, but still installed"
    else
      print_always "  font $font_name: removed"
    fi
  done
}
