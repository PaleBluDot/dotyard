# Doctor's advice for a machine where an older dotyard did the themes.
#
# dotyard doesn't do themes any more. What an older version made for one is still there
# and keeps working, because dotyard never deletes it. doctor says what isn't used any
# more, and what doesn't work without a theme. Nothing here makes doctor fail.

# The folder where the current theme is, in the home folder. Omarchy uses the same one.
readonly CURRENT_THEME_FOLDER=".local/state/omarchy/current"

# Says that the theme setting in dotyard.conf does nothing. Nothing without one.
warn_about_old_theme_setting() {
  local line_number section key
  while IFS="$CONF_SEPARATOR" read -r line_number _ section _ key _; do
    if [[ $section == settings && $key == theme ]]; then
      log warn "$(print_config_line_mistake "$line_number" "dotyard doesn't do themes any more, so this line can go")"
    fi
  done <<<"$MACHINE_CONFIG_LINES"
}

# Names every link in the configs of this machine's tools that leads to a file of the
# current theme that isn't there, and says what to do. That happens when the theme's
# folder was deleted, or on a machine that never had a theme.
warn_about_links_to_missing_theme() {
  local tool destination config_folder link_path link_target
  if [[ $MANIFEST_IS_VALID != true ]]; then
    return 0
  fi
  while IFS= read -r tool; do
    # The first part of each line is the source in the dotfiles repo.
    while IFS=$'\t' read -r _ destination; do
      config_folder="$(full_destination_path "$destination")"
      if [[ ! -d $config_folder ]]; then
        continue
      fi
      # -print0 and -d '': a name can have a line break in it.
      while IFS= read -r -d '' link_path; do
        # -e follows the link, so this skips the ones that work.
        if [[ -e $link_path ]] || ! link_target="$(readlink "$link_path")"; then
          continue
        fi
        if [[ $link_target == *"$CURRENT_THEME_FOLDER/"* ]]; then
          log warn "$tool: $(shorten_home_path "$link_path") links to a theme file that isn't there: $(shorten_home_path "$link_target"). dotyard doesn't make theme files any more: make it with a script of your own, for example from a hook (see docs/hooks.md), or correct or remove the link"
        fi
      # The / at the end makes find look in the folder that a link leads to.
      done < <(find "$config_folder/" -type l -print0 2>/dev/null)
    done < <(list_tool_links "$tool")
  done < <(list_config_tools)
}
