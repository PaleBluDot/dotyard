# Makes a theme the current one.
#
# It fills in the templates, puts them where the configs look for them, runs the
# dotfiles repo's theme hook, and tells running programs to read their colours
# again. With Omarchy installed, Omarchy does all of that.

# The folder where the new theme is made. Empty when there is none.
NEW_THEME_FOLDER=""

# Stops apply_theme with exit code 1. Only the subshell it runs in ends, not
# dotyard.
#   $1: the message
stop_applying_theme() {
  print_theme_warning "$1"
  exit 1
}

# Removes a new theme that wasn't finished.
remove_unfinished_theme() {
  if [[ -n $NEW_THEME_FOLDER && -d $NEW_THEME_FOLDER ]]; then
    rm -rf "$NEW_THEME_FOLDER"
  fi
}

# Applies a theme.
#   $1: the theme
# Exit code: not 0 when it failed. The old theme is then still there.
#
# The ( ) instead of { } makes this a separate process, so its options and traps
# don't change dotyard's. A command that fails doesn't stop it: a program that
# can't be reloaded is no reason to leave the theme half done. What matters is
# checked.
apply_theme() (
  set +eE +o pipefail
  trap - ERR EXIT
  trap remove_unfinished_theme EXIT

  # "Sonic Night" and "sonic-night" are the same theme, as in Omarchy.
  theme="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr ' ' '-')"
  case "$theme" in
    .* | */* | "") stop_applying_theme "invalid theme name: $theme" ;;
  esac

  if command -v omarchy-theme-set >/dev/null 2>&1; then
    exec omarchy-theme-set "$theme"
  elif theme_is_managed_by_omarchy; then
    exec "${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-theme-set" "$theme"
  fi

  if [[ ! -f $(print_theme_folder "$theme")/colors.toml ]]; then
    stop_applying_theme "no theme '$theme' (no $(print_theme_folder "$theme")/colors.toml)"
  fi

  mkdir -p "$CURRENT_THEME_PARENT" || stop_applying_theme "can't create $CURRENT_THEME_PARENT"
  # Next to the old theme, so that putting it in place is only a rename.
  NEW_THEME_FOLDER="$(mktemp -d "$CURRENT_THEME_PARENT/next-theme.XXXXXX")" ||
    stop_applying_theme "can't make a temp folder in $CURRENT_THEME_PARENT"
  copy_theme_files "$theme" "$NEW_THEME_FOLDER"
  fill_theme_templates "$theme" "$NEW_THEME_FOLDER"
  replace_current_theme "$theme"
  run_theme_hook "$theme"
  set_vscode_theme "$theme"
  reload_programs_with_theme
)

# Copies the files that a theme has itself. They go before a template with the
# same name. Folders are left out: they are Omarchy's wallpapers.
#   $1: the theme
#   $2: the folder to copy to
copy_theme_files() {
  local theme_file
  for theme_file in "$(print_theme_folder "$1")"/*; do
    if [[ -f $theme_file ]]; then
      cp "$theme_file" "$2/"
    fi
  done
}

# Fills in the templates of the installed tools, except the ones that the theme
# has a file for.
#   $1: the theme
#   $2: the folder for the filled-in files
fill_theme_templates() {
  local theme="$1" output_folder="$2" theme_folder file_name is_light=0
  local -a template_paths=()
  theme_folder="$(print_theme_folder "$theme")"
  while IFS= read -r file_name; do
    if [[ -n $file_name && ! -e $output_folder/$file_name ]]; then
      template_paths+=("$DOTYARD_REPO/config/theme/templates/$file_name.tpl")
    fi
  done <<<"$(list_used_theme_templates)"
  if [[ ${#template_paths[@]} -eq 0 ]]; then
    return 0
  fi
  if [[ -f $theme_folder/light.mode ]]; then
    is_light=1
  fi
  # LC_ALL=C: awk then works with bytes, the same way on every system.
  LC_ALL=C awk -v colors_file="$theme_folder/colors.toml" -v output_folder="$output_folder" -v is_light="$is_light" \
    "$(print_theme_awk_program)" "${template_paths[@]}" || stop_applying_theme "rendering $theme failed"
  warn_about_unfilled_theme_files "$theme" "$output_folder" "${template_paths[@]}"
}

# Warns when a filled-in file is empty or still has a placeholder.
#   $1: the theme
#   $2: the folder with the filled-in files
#   $3 and on: the templates they were made from
warn_about_unfilled_theme_files() {
  local theme="$1" output_folder="$2" template_path file_name problems="" placeholders
  # "{{ name }}", but not "{{{", which some programs use for folding.
  local placeholder_pattern='\{\{ *[A-Za-z_][^}]*\}\}'
  shift 2
  for template_path in "$@"; do
    file_name="$(basename "$template_path" .tpl)"
    if [[ ! -s $output_folder/$file_name ]]; then
      problems="$problems $file_name (empty)"
    elif grep -Eq "$placeholder_pattern" "$output_folder/$file_name"; then
      placeholders="$(grep -Eo "$placeholder_pattern" "$output_folder/$file_name" | sort -u | tr '\n' ' ' | sed 's/ $//')"
      problems="$problems $file_name ($placeholders)"
    fi
  done
  if [[ -n $problems ]]; then
    print_theme_warning "$theme: placeholders it doesn't define:$problems"
  fi
}

# Puts the new theme in place of the current one, and saves its name. When that
# fails, the old theme goes back.
#   $1: the theme
replace_current_theme() {
  local old_theme_folder=""
  if [[ -e $CURRENT_THEME_FOLDER || -L $CURRENT_THEME_FOLDER ]]; then
    old_theme_folder="$CURRENT_THEME_PARENT/previous-theme.$$"
    mv "$CURRENT_THEME_FOLDER" "$old_theme_folder" ||
      stop_applying_theme "can't move the old $CURRENT_THEME_FOLDER aside"
  fi
  if ! mv "$NEW_THEME_FOLDER" "$CURRENT_THEME_FOLDER"; then
    if [[ -n $old_theme_folder ]]; then
      mv "$old_theme_folder" "$CURRENT_THEME_FOLDER"
    fi
    stop_applying_theme "can't move the new theme into $CURRENT_THEME_FOLDER"
  fi
  # It isn't unfinished any more.
  NEW_THEME_FOLDER=""
  if [[ -n $old_theme_folder ]]; then
    rm -rf "$old_theme_folder"
  fi
  # Through another file, so that the name is never half written.
  printf '%s\n' "$1" >"$CURRENT_THEME_NAME_FILE.$$" && mv "$CURRENT_THEME_NAME_FILE.$$" "$CURRENT_THEME_NAME_FILE"
}

# Runs the theme hook of the dotfiles repo, which Omarchy also runs. THEME_SET
# tells it that all templates are filled in already. It gets both variables under
# the names of the old dotfiles script too.
#   $1: the theme
run_theme_hook() {
  local hook_path="$DOTYARD_REPO/config/omarchy/hooks/theme-set.d/60-dotfiles-theme"
  if [[ -f $hook_path ]]; then
    DOTYARD_THEME_SET=1 DOTFILES_THEME_SET=1 \
      DOTFILES_THEME_NO_RELOAD="${DOTYARD_THEME_NO_RELOAD:-}" \
      run_with_old_variable_names bash "$hook_path" "$1"
  fi
}

# Tells running terminals to read their colours again.
reload_programs_with_theme() {
  # Alacritty notices that its config was touched.
  if [[ -f $HOME/.config/alacritty/alacritty.toml ]]; then
    touch "$HOME/.config/alacritty/alacritty.toml"
  fi
  if command -v pkill >/dev/null 2>&1; then
    pkill -USR1 -x kitty >/dev/null 2>&1 || true
    # Ghostty on macOS doesn't know this signal.
    if [[ $(uname -s) != Darwin ]]; then
      pkill -USR2 -x ghostty >/dev/null 2>&1 || true
    fi
  fi
}
