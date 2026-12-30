# Sets the colour theme of VS Code.
#
# A theme can have a vscode.json: {"name": "...", "extension": "..."}. The name
# goes into VS Code's settings, and the extension is installed when it is
# missing. Without that file, VS Code is left alone.

# Prints one field of a vscode.json.
#   $1: the field
#   $2: the file
read_vscode_theme_field() {
  sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$2" | head -n 1
}

# Prints the command of an editor. On macOS that can be the one inside the app.
# Nothing when the editor isn't installed.
#   $1: code or code-insiders
#   $2: the name of the app on macOS
print_vscode_command_for_theme() {
  local editor="$1" command_in_app="/Applications/$2.app/Contents/Resources/app/bin/$1"
  if command -v "$editor" 2>/dev/null; then
    return 0
  fi
  if [[ $(uname -s) == Darwin && -x $command_in_app ]]; then
    echo "$command_in_app"
  fi
}

# Prints the settings.json of an editor.
#   $1: the name of the editor's folder: Code or "Code - Insiders"
print_vscode_settings_for_theme() {
  if [[ $(uname -s) == Darwin ]]; then
    echo "$HOME/Library/Application Support/$1/User/settings.json"
  else
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/$1/User/settings.json"
  fi
}

# Says whether the theme may be written in a settings.json. What counts is the place
# that would really be written, with the links in every folder above it followed.
# That has to be the editor's own settings.json, or a file in the dotfiles repo.
# Anywhere else, dotyard would change a file that isn't VS Code's.
#   $1: the settings.json. It doesn't have to exist yet.
# Exit code: 1 when it may not, also for a link to a missing file.
vscode_settings_can_get_theme() {
  local settings_file="$1" config_folder real_config_folder real_file
  # -e follows links, so this is a link to nothing, or links in a circle.
  if [[ -L $settings_file && ! -e $settings_file ]]; then
    return 1
  fi
  # First the file itself, when it is a link, and then the folders above it.
  find_real_file "$settings_file" || return 1
  real_file="$(print_real_path "$REAL_FILE_PATH")"
  # The folder that has Code/User/settings.json in it. Only links up to here are
  # followed: a link at Code or User must not decide what the editor's own file is.
  config_folder="$(dirname "$(dirname "$(dirname "$settings_file")")")"
  real_config_folder="$(print_real_path "$config_folder")"
  [[ $real_file == "$real_config_folder${settings_file#"$config_folder"}" ]] ||
    is_inside_dotfiles_repo "$real_file"
}

# Writes the colour theme into a settings.json. The file can have comments, so
# it is changed as text: the old value is replaced, or a new line goes after the
# first {. The rest stays as it is.
#   $1: the settings.json
#   $2: the name of the colour theme
# Exit code: 1 when the file can't be written.
write_vscode_color_theme() {
  local settings_file="$1" color_theme="$2" new_settings_file
  if [[ ! -s $settings_file ]]; then
    mkdir -p "$(dirname "$settings_file")" || return 1
    printf '{\n  "workbench.colorTheme": "%s"\n}\n' "$color_theme" >"$settings_file"
    return
  fi
  new_settings_file="$(mktemp "${TMPDIR:-/tmp}/theme-set.XXXXXX")" || return 1
  COLOR_THEME="$color_theme" awk '
    BEGIN {
      old_setting = "\"workbench\\.colorTheme\"[ \t]*:[ \t]*\"[^\"]*\""
      new_setting = "\"workbench.colorTheme\": \"" ENVIRON["COLOR_THEME"] "\""
    }
    { lines[NR] = $0 }
    # Lines that start with // are comments.
    !setting_line && $0 !~ /^[ \t]*\/\// && match($0, old_setting) { setting_line = NR; setting_start = RSTART; setting_length = RLENGTH }
    !brace_line && $0 !~ /^[ \t]*\/\// && index($0, "{") { brace_line = NR }
    END {
      for (i = 1; i <= NR; i++) {
        if (i == setting_line) {
          print substr(lines[i], 1, setting_start - 1) new_setting substr(lines[i], setting_start + setting_length)
        } else if (!setting_line && i == brace_line) {
          # The setting goes on a line of its own after the {.
          brace = index(lines[i], "{")
          after_brace = substr(lines[i], brace + 1)
          print substr(lines[i], 1, brace)
          print "  " new_setting ","
          if (after_brace ~ /[^ \t]/) print after_brace
        } else print lines[i]
      }
    }
  ' "$settings_file" >"$new_settings_file" || {
    rm -f "$new_settings_file"
    return 1
  }
  # cat and not mv: when settings.json is a link, it has to stay one.
  if ! cmp -s "$new_settings_file" "$settings_file"; then
    cat "$new_settings_file" >"$settings_file" || {
      rm -f "$new_settings_file"
      return 1
    }
  fi
  rm -f "$new_settings_file"
}

# Installs the extension of a theme and sets the colour theme, in one editor.
#   $1: the editor's command. Nothing happens when it is empty.
#   $2: the editor's settings.json
#   $3: the name of the colour theme
#   $4: the extension, or nothing
set_theme_in_vscode_editor() {
  local editor_command="$1" settings_file="$2" color_theme="$3" extension="$4"
  if [[ -z $editor_command ]]; then
    return 0
  fi
  # The user's own vscode hook, in ~/.config/dotyard/hooks/, makes and installs
  # this extension.
  if [[ -n $extension && $extension != local.dotfiles-themes ]] &&
    ! "$editor_command" --list-extensions 2>/dev/null | grep -Fxiq "$extension"; then
    if ! "$editor_command" --install-extension "$extension" >/dev/null 2>&1; then
      print_theme_warning "VS Code: installing $extension with $editor_command failed"
    fi
  fi
  if ! vscode_settings_can_get_theme "$settings_file"; then
    print_theme_warning "VS Code: $settings_file is a link to a missing file, or to a file outside VS Code's folder and your dotfiles repo, so the theme isn't written in it"
  elif ! write_vscode_color_theme "$settings_file" "$color_theme"; then
    print_theme_warning "VS Code: can't write $settings_file"
  fi
}

# Sets the colour theme in VS Code and VS Code Insiders, when the theme has one.
#   $1: the theme
set_vscode_theme() {
  local theme="$1" theme_file color_theme extension
  theme_file="$(print_theme_folder "$theme")/vscode.json"
  if [[ ! -f $theme_file ]]; then
    return 0
  fi
  color_theme="$(read_vscode_theme_field name "$theme_file")"
  extension="$(read_vscode_theme_field extension "$theme_file")"
  case "$color_theme" in
    "" | *[\"\\]*)
      print_theme_warning "$theme: vscode.json needs a \"name\" without quotes or backslashes"
      return 0
      ;;
  esac
  # A wrong extension name isn't installed, but the colour theme is still set.
  case "$extension" in
    *[!A-Za-z0-9._-]*) extension="" ;;
  esac
  set_theme_in_vscode_editor "$(print_vscode_command_for_theme code "Visual Studio Code")" \
    "$(print_vscode_settings_for_theme "Code")" "$color_theme" "$extension"
  set_theme_in_vscode_editor "$(print_vscode_command_for_theme code-insiders "Visual Studio Code - Insiders")" \
    "$(print_vscode_settings_for_theme "Code - Insiders")" "$color_theme" "$extension"
}
