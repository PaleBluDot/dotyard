# Keeps the theme up to date on machines without Omarchy.
#
# render_theme_if_changed runs theme_set only when the theme, its colours, a template or
# the installed tools changed. Omarchy does this by itself.

# Omarchy renders the templates on every theme change and runs the
# theme-set hooks. Elsewhere (macOS, Windows, other Linux), link and update
# keep the machine's theme current with theme_set (above): it fills
# config/theme/templates/ (for the tools installed here) from the theme's
# colors.toml into the same folder Omarchy uses, so every config points at
# one place, then runs the dotfiles theme hook. settings.theme is only the
# first theme: once one was chosen here (theme.name, by theme-set or by
# hand), that one stays and is re-rendered. Only when the theme, its
# colours, a template, the installed tools or theme-set changed.
THEME_STATE_DIR="$HOME/.local/state/omarchy/current/theme"
THEME_CHANGED=false
render_theme_if_changed() {
  THEME_CHANGED=false
  # theme-set writes theme.name too, so Omarchy is found by its own command.
  if command -v omarchy-theme-set >/dev/null 2>&1 || [[ -x ${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-theme-set ]]; then
    log debug "theme: Omarchy renders the theme here; settings.theme is ignored"
    return 0
  fi
  local theme="" name_file="$HOME/.local/state/omarchy/current/theme.name"
  if [[ -f $name_file ]]; then
    theme="$(head -n 1 "$name_file")"
  fi
  if [[ -n $theme ]]; then
    if [[ -n $THEME && $theme != "$THEME" ]]; then
      log debug "theme: $theme was chosen here; settings.theme ($THEME) only sets the first theme"
    fi
  elif [[ -n $THEME ]]; then
    theme="$THEME"
  else
    log debug "theme: no settings.theme in config.yml; nothing to render"
    return 0
  fi
  local colors="$DOTYARD_REPO/config/omarchy/themes/$theme/colors.toml"
  if [[ ! -f $colors ]]; then
    log warn "theme: the theme is $theme, but config/omarchy/themes/$theme/colors.toml doesn't exist"
    return 0
  fi
  local stamp tpl tools
  tools="$(theme_set --tools)"
  stamp="$( { echo "$theme"; echo "$tools"; cat "$colors"; declare -f theme_set; cat "$DOTYARD_REPO/config/theme/tools"; for tpl in "$DOTYARD_REPO/config/theme/templates"/*.tpl; do [[ -f $tpl ]] && cat "$tpl"; done; } | calculate_sha256)"
  if [[ -f $THEME_STATE_DIR/.dotyard-stamp && $(<"$THEME_STATE_DIR/.dotyard-stamp") == "$stamp" ]]; then
    log debug "theme: $theme already rendered"
    return 0
  fi
  if [[ $DRY_RUN == true ]]; then
    log info "dry run, would render the theme templates for $theme and run the theme hook"
    THEME_CHANGED=true
    return 0
  fi
  if ! theme_set --quiet "$theme"; then
    log warn "theme: theme-set $theme failed"
    return 0
  fi
  printf '%s\n' "$stamp" >"$THEME_STATE_DIR/.dotyard-stamp"
  THEME_CHANGED=true
  log success "theme: rendered $(grep -c '^render' <<<"$tools") templates for $theme"
}
