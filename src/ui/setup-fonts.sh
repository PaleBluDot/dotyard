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

# The package that is installed to unpack the downloaded fonts, such as xz-utils. Empty when
# that isn't needed. Set by add_fonts_to_plan.
PLAN_PACKAGE_TO_UNPACK_FONTS=""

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

# Shows which fonts are picked now.
#   $1: a text to put after "none" (optional)
print_picked_fonts() {
  if [[ -n $PICKED_FONTS ]]; then
    print_on_terminal "Fonts: ${PICKED_FONTS// /, }"
  else
    print_on_terminal "Fonts: none${1:-}"
  fi
}

# Asks for the fonts with gum. Afterwards it says what was picked, because gum can leave
# out the row under the cursor, see pick_many_with_gum.
# Exit code: gum's.
pick_fonts_with_gum() {
  local font_name checked_rows="" picked_rows earlier_fonts="$PICKED_FONTS"
  for font_name in $PICKED_FONTS; do
    checked_rows+="${checked_rows:+,}$font_name"
  done
  picked_rows="$(pick_many_with_gum "Terminal fonts with icons (optional)" "$checked_rows" "${SETUP_FONTS[@]}")" || return $?
  PICKED_FONTS=""
  # The earlier ones first, so that the line in dotyard.conf keeps its order.
  for font_name in $earlier_fonts "${SETUP_FONTS[@]}"; do
    if is_line_in_list "$font_name" "$picked_rows" && ! list_has_word "$PICKED_FONTS" "$font_name"; then
      PICKED_FONTS+="${PICKED_FONTS:+ }$font_name"
    fi
  done
  print_picked_fonts " (typing = filter)"
}

# Shows the numbered list of fonts.
#   $1: how many fonts to show
show_numbered_fonts() {
  local index mark
  print_on_terminal "Fonts with icons, for the terminal. Not sure? Press Enter."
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

# Prints the font with a name, as it is in SETUP_FONTS. Nothing when there is none.
#   $1: the name, where capitals don't matter
print_font_with_name() {
  printf '%s\n' "${SETUP_FONTS[@]}" | grep -ixF -- "$1" || true
}

# Switches the fonts in an answer on or off. Says which part of it is wrong.
#   $1: the answer, with names and numbers
#   $2: how many fonts the list shows
switch_typed_fonts() {
  local word font_name number
  local -a words=()
  # One array item per word. Commas are the same as spaces.
  read -r -a words <<<"${1//,/ }"
  for word in ${words[@]+"${words[@]}"}; do
    font_name="$(print_font_with_name "$word")"
    if [[ -n $font_name ]]; then
      switch_font "$font_name"
    elif [[ ! $word =~ ^([0-9-]+|a|A|all)$ ]]; then
      print_on_terminal "  no font or number: $word"
    elif read_picked_numbers "$word" "$2"; then
      for number in "${PICKED_NUMBERS[@]}"; do
        switch_font "${SETUP_FONTS[number - 1]}"
      done
    fi
  done
}

# Asks for the fonts without gum, until the user only presses Enter. There are more than
# 70, so it starts with a short list. After an answer it only shows the picked fonts: the
# whole list would push a message off the screen.
# Exit code: 1 when the user wants to leave.
pick_fonts_by_number() {
  local shown_count="$FIRST_FONT_COUNT" more_choice="m = more, "
  show_numbered_fonts "$shown_count"
  while true; do
    ask_for_answer "Enter = continue, q = leave, ${more_choice}or numbers or names to switch: "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER ]]; then
      return 0
    fi
    if [[ -n $more_choice && ($TYPED_ANSWER == m || $TYPED_ANSWER == M) ]]; then
      shown_count=${#SETUP_FONTS[@]}
      more_choice=""
      show_numbered_fonts "$shown_count"
    else
      switch_typed_fonts "$TYPED_ANSWER" "$shown_count"
      print_picked_fonts
    fi
  done
}

# ─── The summary ────────────────────────────────────────────────────────

# Prints the package that has to be installed to unpack downloaded fonts. Nothing when it
# isn't needed. The same rule as in require_programs_for_fonts, which installs it.
print_package_to_unpack_fonts() {
  # The tar of macOS unpacks these files by itself.
  if [[ $DOTYARD_OS == macos ]] || command -v xz >/dev/null 2>&1; then
    return 0
  fi
  if [[ $PKG_MANAGER == apt ]]; then
    echo "xz-utils"
  else
    echo "xz"
  fi
}

# Puts the fonts in the lines of the summary where they belong. Also the ones that are in
# dotyard.conf already but not installed, and the ones that the user took out of the file.
add_fonts_to_plan() {
  local font_name manager remembered_fonts needed_package
  PLAN_FONTS_TO_INSTALL=""
  PLAN_FONTS_TO_REMOVE=""
  PLAN_FONTS_TO_SAVE=""
  PLAN_FONTS_TO_TAKE_OFF=""
  PLAN_PACKAGE_TO_UNPACK_FONTS=""
  if [[ -n $(print_reason_for_no_fonts) ]]; then
    return 0
  fi
  load_installed_font_files
  for font_name in $PICKED_FONTS; do
    if ! font_is_installed "$font_name"; then
      PLAN_FONTS_TO_INSTALL+="${PLAN_FONTS_TO_INSTALL:+, }$font_name"
      # Its own package, or the one that unpacks a downloaded font.
      if font_has_package_here "$font_name"; then
        needed_package="$FONT_PACKAGE"
      else
        needed_package="$(print_package_to_unpack_fonts)"
        PLAN_PACKAGE_TO_UNPACK_FONTS="$needed_package"
      fi
      if [[ -n $needed_package ]] && package_manager_uses_root "$PKG_MANAGER"; then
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
  if [[ -n $PLAN_PACKAGE_TO_UNPACK_FONTS ]]; then
    # On a line of its own under the fonts: together they can be wider than 80 columns.
    print_on_terminal "$(printf '  %-24s %s' "" "(also installs $PLAN_PACKAGE_TO_UNPACK_FONTS, to unpack them)")"
  fi
  print_setup_plan_line "remove fonts" "$PLAN_FONTS_TO_REMOVE"
  print_setup_plan_line "add to your fonts" "$PLAN_FONTS_TO_SAVE${PLAN_FONTS_TO_SAVE:+ (installed already)}"
  print_setup_plan_line "take off your fonts" "$PLAN_FONTS_TO_TAKE_OFF${PLAN_FONTS_TO_TAKE_OFF:+ (not removed)}"
}

# ─── The work ───────────────────────────────────────────────────────────

# Takes all fonts out of dotyard.conf. Not for a dry run: the caller checks that.
# [[fonts]] itself stays, with its comments.
# Exit code: 1, with the file unchanged, when it has a mistake in it or can't be written.
remove_fonts_from_config() {
  # With a mistake in the file, it isn't sure which section a line belongs to.
  read_conf_file "$DOTYARD_CONFIG" settings >/dev/null || return 1
  replace_conf_file "$DOTYARD_CONFIG" print_config_without_fonts
}

# Prints dotyard.conf without the line nerd in [[fonts]], for remove_fonts_from_config.
# Exit code: 1 when the file can't be read or printing fails.
print_config_without_fonts() {
  local line current_section=""
  while IFS= read -r line || [[ -n $line ]]; do
    split_conf_line "$line"
    if [[ $LINE_KIND == section ]]; then
      current_section="$LINE_SECTION"
    elif [[ $LINE_KIND == value && $current_section == fonts && $LINE_KEY == nerd ]]; then
      continue
    fi
    printf '%s\n' "$line" || return 1
  done <"$DOTYARD_CONFIG"
}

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
    remove_fonts_from_config && read_machine_config_again && return 0
  fi
  log error "couldn't save your fonts in $(shorten_home_path "$DOTYARD_CONFIG"), so they stay as they are"
  SETUP_FAILED=true
  PLAN_FONTS_TO_INSTALL=""
  PLAN_FONTS_TO_REMOVE=""
}

# Prints the name that programs show for a font from Nerd Fonts. Nothing for the few fonts
# that have several names, such as Monaspace.
#   $1: the font
print_font_name_in_programs() {
  set_font_fields "$1"
  # The files of Hack start with HackNerdFont, and programs show Hack Nerd Font.
  if [[ $FONT_FILE_PATTERN == *NerdFont && $FONT_FILE_PATTERN != *"["* ]]; then
    echo "${FONT_FILE_PATTERN%NerdFont} Nerd Font"
  fi
}

# Installs and removes the fonts in the summary, and shows how it went.
apply_picked_fonts() {
  local font_name failed_words name_in_programs="" installed_a_font=false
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
      installed_a_font=true
      name_in_programs="${name_in_programs:-$(print_font_name_in_programs "$font_name")}"
    fi
  done
  if [[ $installed_a_font == true ]]; then
    # Fits in 80 columns, also with the longest name.
    NEXT_STEPS+="Choose a font in your terminal's settings${name_in_programs:+, e.g. \"$name_in_programs\"}"$'\n'
  fi
  load_installed_font_files
  for font_name in ${PLAN_FONTS_TO_REMOVE//,/}; do
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: remove font $font_name"
      REMOVED_TOOLS+="${REMOVED_TOOLS:+, }font $font_name (removed)"
    elif list_has_word "$failed_words" "$font_name"; then
      continue
    elif font_is_installed "$font_name"; then
      # Its package is in [[packages]] too, or something else needs it.
      print_always "  font $font_name: off your list, but still installed"
    else
      print_always "  font $font_name: removed"
      REMOVED_TOOLS+="${REMOVED_TOOLS:+, }font $font_name (removed)"
    fi
  done
}
