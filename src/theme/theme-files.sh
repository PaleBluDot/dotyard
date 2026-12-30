# Finds the themes and the templates in the dotfiles repo.
#
# A theme is a folder with a colors.toml. A template is a config file with
# placeholders for the colours, such as bat.tmTheme.tpl. It is only used when
# its tool is installed.
#
# Every function in this folder has "theme" in its name: render-theme.sh uses
# that to notice when the theme code has changed.

# The folder Omarchy uses for the current theme. The configs point at it, so
# dotyard puts the theme there too.
CURRENT_THEME_PARENT="$HOME/.local/state/omarchy/current"
CURRENT_THEME_FOLDER="$CURRENT_THEME_PARENT/theme"

# Has the name of the current theme.
CURRENT_THEME_NAME_FILE="$CURRENT_THEME_PARENT/theme.name"

# Prints a warning about a theme.
#   $1: the message
print_theme_warning() {
  # The names and placeholders in it come from the repo.
  set_text_without_control_characters "$1"
  printf 'theme-set: %s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS" >&2
}

# Prints the full path of a theme's folder in the dotfiles repo.
#   $1: the theme
print_theme_folder() {
  echo "$DOTYARD_REPO/config/omarchy/themes/$1"
}

# Prints the name of the current theme. Nothing when there is none.
print_current_theme() {
  if [[ -f $CURRENT_THEME_NAME_FILE ]]; then
    head -n 1 "$CURRENT_THEME_NAME_FILE"
  fi
}

# Prints the names of the themes in the dotfiles repo, one per line. Leaves out a
# name with control characters: gum would send them to the terminal.
list_themes() {
  local colors_file theme
  for colors_file in "$DOTYARD_REPO/config/omarchy/themes"/*/colors.toml; do
    theme="$(basename "$(dirname "$colors_file")")"
    if [[ -f $colors_file && $theme != *[[:cntrl:]]* ]]; then
      printf '%s\n' "$theme"
    fi
  done
}

# Says whether Omarchy is installed. It then takes care of the theme itself.
theme_is_managed_by_omarchy() {
  command -v omarchy-theme-set >/dev/null 2>&1 ||
    [[ -x ${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-theme-set ]]
}

# Prints the tools of a template from config/theme/tools: commands and paths,
# with commas between. A line there looks like "bat.tmTheme: bat, batcat".
#   $1: the name of the file the template makes, such as bat.tmTheme
print_theme_template_tools() {
  local line
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line == "$1:"* ]]; then
      echo "${line#*:}"
      return 0
    fi
  done <"$DOTYARD_REPO/config/theme/tools"
}

# Says whether the tool of a template is installed. One of its commands or
# paths is enough. A template without a line in config/theme/tools isn't used.
#   $1: the name of the file the template makes
theme_template_is_used() {
  local tools tool
  if [[ ! -f $DOTYARD_REPO/config/theme/tools ]]; then
    return 1
  fi
  tools="$(print_theme_template_tools "$1")"
  if [[ -z $tools ]]; then
    return 1
  fi
  # Take the names off the front, one by one.
  tools="$tools,"
  while [[ -n $tools ]]; do
    tool="${tools%%,*}"
    tools="${tools#*,}"
    # Without the spaces around it.
    tool="$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' <<<"$tool")"
    # In quotes, because the file has a real ~ here.
    if [[ $tool == "~/"* ]]; then
      tool="$HOME/${tool#"~/"}"
    fi
    if [[ $tool == /* && -e $tool ]]; then
      return 0
    fi
    # type -P only finds programs. command -v would also find dotyard's functions.
    if [[ -n $tool && $tool != /* ]] && type -P "$tool" >/dev/null; then
      return 0
    fi
  done
  return 1
}

# Prints the templates that are used on this machine, one per line: the names
# of the files they make.
list_used_theme_templates() {
  local template_path file_name
  for template_path in "$DOTYARD_REPO/config/theme/templates"/*.tpl; do
    [[ -f $template_path ]] || continue
    file_name="$(basename "$template_path" .tpl)"
    if theme_template_is_used "$file_name"; then
      echo "$file_name"
    fi
  done
}
