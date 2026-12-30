# Keeps the theme up to date on machines without Omarchy.
#
# link, add and update call render_theme_if_changed. It applies the theme again
# only when something changed, because that takes a moment.

# Has a checksum of everything the current theme was made from.
THEME_CHECKSUM_FILE="$CURRENT_THEME_FOLDER/.dotyard-stamp"

# Prints the theme this machine should have. That is the one that was chosen
# here before. The setting in dotyard.conf is only for the first time. Nothing
# when there is neither.
print_wanted_theme() {
  local current_theme
  current_theme="$(print_current_theme)"
  if [[ -z $current_theme ]]; then
    echo "$THEME"
    return 0
  fi
  if [[ $current_theme != "$THEME" ]]; then
    log debug "theme: $current_theme was chosen here; settings.theme (${THEME:-not set}) only sets the first theme"
  fi
  echo "$current_theme"
}

# Prints a checksum of everything a theme is made from: its name, its colours,
# the templates, the installed tools, and dotyard's own theme functions.
#   $1: the theme
#   $2: the names of the templates that are used here
print_theme_checksum() {
  local template_path
  {
    echo "$1"
    echo "$2"
    cat "$(print_theme_folder "$1")/colors.toml"
    # The code of every function with "theme" in its name.
    # shellcheck disable=SC2046
    declare -f $(compgen -A function | grep theme)
    cat "$DOTYARD_REPO/config/theme/tools"
    for template_path in "$DOTYARD_REPO/config/theme/templates"/*.tpl; do
      if [[ -f $template_path ]]; then
        cat "$template_path"
      fi
    done
  } | calculate_sha256
}

# Applies the theme when something it is made from has changed. Problems are
# only a warning: the tools still work without the theme.
render_theme_if_changed() {
  local theme used_templates checksum
  if theme_is_managed_by_omarchy; then
    log debug "theme: Omarchy renders the theme here; settings.theme is ignored"
    return 0
  fi
  theme="$(print_wanted_theme)"
  if [[ -z $theme ]]; then
    log debug "theme: none chosen; nothing to render"
    return 0
  fi
  if [[ ! -f $(print_theme_folder "$theme")/colors.toml ]]; then
    log warn "theme: the theme is $theme, but config/omarchy/themes/$theme/colors.toml doesn't exist"
    return 0
  fi

  used_templates="$(list_used_theme_templates)"
  checksum="$(print_theme_checksum "$theme" "$used_templates")"
  if [[ -f $THEME_CHECKSUM_FILE && $(<"$THEME_CHECKSUM_FILE") == "$checksum" ]]; then
    log debug "theme: $theme already rendered"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would render the theme templates for $theme and run the theme hook"
    return 0
  fi
  if ! apply_theme "$theme"; then
    log warn "theme: theme-set $theme failed"
    return 0
  fi
  printf '%s\n' "$checksum" >"$THEME_CHECKSUM_FILE"
  log success "theme: rendered $(grep -c . <<<"$used_templates") templates for $theme"
}
