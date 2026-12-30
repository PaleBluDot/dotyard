# The setup screen, where you choose the tools for this machine.
#
# _screen_tools shows the lists, asks for confirmation, and then links and
# unlinks the tools that were picked.

# The interactive setup: every tool used on this platform. Step 1 picks
# the tools ([x] = in config.yml; required ones can't be switched off),
# step 2 which of them are required here. Then each picked tool is linked
# (install, link, hook) and each one switched off is unlinked (package and
# links removed).
INTERACTIVE_FAILED=false
_screen_tools() {
  local -a names=() selected=() before=() required=()
  local name mark i n
  while IFS= read -r name; do
    _tool_is_used_here "$name" || continue
    names+=("$name")
    if _tool_is_listed "$name"; then
      selected+=(true)
      before+=(true)
    else
      selected+=(false)
      before+=(false)
    fi
    if _tool_is_required "$name"; then
      required+=(true)
    else
      required+=(false)
    fi
  done < <(manifest_tools)

  ui ""
  if [[ ${#names[@]} -eq 0 ]]; then
    ui "Tools: none for ${PLATFORM:-this platform} (add them to manifest.yml)"
    return 0
  fi

  # Step 1: the tools.
  if _use_gum; then
    local -a rows=()
    local checked="" chosen row
    GUM_WIDTH=4
    for name in "${names[@]}"; do
      if [[ ${#name} -gt $GUM_WIDTH ]]; then
        GUM_WIDTH=${#name}
      fi
    done
    for ((i = 0; i < ${#names[@]}; i++)); do
      row="$(_gum_row "${names[i]}" "$([[ ${required[i]} == true ]] && echo required)")"
      rows+=("$row")
      if [[ ${selected[i]} == true ]]; then
        checked="${checked:+$checked,}$row"
      fi
    done
    if ! chosen="$(_gum_pick "Tools used here (keys below; required ones stay on)" "$checked" "${rows[@]}")"; then
      ui "Cancelled; nothing changed."
      return 0
    fi
    for ((i = 0; i < ${#names[@]}; i++)); do
      if [[ $'\n'$chosen$'\n' == *$'\n'"${rows[i]}"$'\n'* ]]; then
        selected[i]=true
      elif [[ ${required[i]} == true ]]; then
        ui "  ${names[i]} is required here; dotyard unlink --force ${names[i]} removes it."
        selected[i]=true
      else
        selected[i]=false
      fi
    done
  fi
  while ! _use_gum; do
    ui "Tools ([x] = used here, [R] = required here):"
    for ((i = 0; i < ${#names[@]}; i++)); do
      mark=" "
      if [[ ${required[i]} == true ]]; then
        mark="R"
      elif [[ ${selected[i]} == true ]]; then
        mark="x"
      fi
      ui "$(printf '  %2d) [%s] %-16s %s' "$((i + 1))" "$mark" "${names[i]}" "$(_state_text "${names[i]}")")"
    done
    _ask "Enter = continue, or numbers to switch on/off (a = all on): "
    if [[ -z $ANSWER ]]; then
      break
    fi
    if [[ $ANSWER == a || $ANSWER == A ]]; then
      for ((i = 0; i < ${#names[@]}; i++)); do
        selected[i]=true
      done
    elif _parse_picks "$ANSWER" "${#names[@]}"; then
      for n in "${PICKS[@]}"; do
        if [[ ${required[n - 1]} == true ]]; then
          ui "  ${names[n - 1]} is required here; dotyard unlink --force ${names[n - 1]} removes it."
        elif [[ ${selected[n - 1]} == true ]]; then
          selected[n - 1]=false
        else
          selected[n - 1]=true
        fi
      done
    fi
    ui ""
  done

  # Step 2: which picked tools are required here. Only the ones that
  # aren't yet can be switched (unlink --force takes one off).
  local -a picked=()
  for ((i = 0; i < ${#names[@]}; i++)); do
    if [[ ${selected[i]} == true ]]; then
      picked+=("$i")
    fi
  done
  if [[ ${#picked[@]} -gt 0 ]]; then
    local -a was_required=("${required[@]}")
    ui ""
    if _use_gum; then
      local -a req_rows=()
      local req_checked="" req_chosen
      for i in "${picked[@]}"; do
        req_rows+=("${names[i]}")
        if [[ ${required[i]} == true ]]; then
          req_checked="${req_checked:+$req_checked,}${names[i]}"
        fi
      done
      if ! req_chosen="$(_gum_pick "Required here: unlink and this screen keep them (keys below)" "$req_checked" "${req_rows[@]}")"; then
        ui "Cancelled; nothing changed."
        return 0
      fi
      for i in "${picked[@]}"; do
        if [[ $'\n'$req_chosen$'\n' == *$'\n'"${names[i]}"$'\n'* ]]; then
          required[i]=true
        elif [[ ${was_required[i]} == true ]]; then
          ui "  ${names[i]} is already required; dotyard unlink --force ${names[i]} takes it off."
        else
          required[i]=false
        fi
      done
    fi
    while ! _use_gum; do
      ui "Required here ([R] = unlink and this screen keep it):"
      for ((n = 0; n < ${#picked[@]}; n++)); do
        i="${picked[n]}"
        mark=" "
        if [[ ${required[i]} == true ]]; then
          mark="R"
        fi
        ui "$(printf '  %2d) [%s] %s' "$((n + 1))" "$mark" "${names[i]}")"
      done
      _ask "Enter = continue, or numbers to switch required on/off: "
      if [[ -z $ANSWER ]]; then
        break
      fi
      if _parse_picks "$ANSWER" "${#picked[@]}"; then
        for n in "${PICKS[@]}"; do
          i="${picked[n - 1]}"
          if [[ ${was_required[i]} == true ]]; then
            ui "  ${names[i]} is already required; dotyard unlink --force ${names[i]} takes it off."
          elif [[ ${required[i]} == true ]]; then
            required[i]=false
          else
            required[i]=true
          fi
        done
      fi
      ui ""
    done
  fi

  # Step 3: the theme (theme_set list: the repo's themes, * = the
  # current one). Applied after the tools, so their templates render.
  local -a themes=()
  local line current_theme="" theme_pick=""
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    # "* slug" = the current one, "  slug" the others.
    if [[ $line == "* "* ]]; then
      current_theme="${line:2}"
    fi
    themes+=("${line:2}")
  done < <(theme_set list 2>/dev/null)
  if [[ ${#themes[@]} -gt 0 ]]; then
    ui ""
    if _use_gum; then
      if ! theme_pick="$(_gum_pick_one "Theme${current_theme:+ (now: $current_theme)} (keys below)" "$current_theme" "${themes[@]}")"; then
        ui "Cancelled; nothing changed."
        return 0
      fi
    else
      ui "Theme${current_theme:+ (now: $current_theme)}:"
      for ((n = 0; n < ${#themes[@]}; n++)); do
        ui "$(printf '  %2d) %s' "$((n + 1))" "${themes[n]}")"
      done
      while true; do
        _ask "Theme number, Enter = keep ${current_theme:-as it is}: "
        if [[ -z $ANSWER ]]; then
          break
        fi
        if [[ $ANSWER =~ ^[0-9]+$ && $ANSWER -ge 1 && $ANSWER -le ${#themes[@]} ]]; then
          theme_pick="${themes[ANSWER - 1]}"
          break
        fi
        ui "  a number from 1 to ${#themes[@]}"
      done
    fi
  fi

  # Step 4: the login shell, asked once (settings.shell; --force asks
  # again). Starts on the one in config.yml, else the current login shell,
  # else zsh. The pick is linked and required here; chsh runs after the
  # tools.
  local -a shells=()
  local shell_now="" shell_start="" shell_pick=""
  if [[ $PLATFORM != windows && ( -z $(_cfg_setting shell) || $FORCE == true ) ]]; then
    for name in $SHELLS; do
      if _tool_is_used_here "$name"; then
        shells+=("$name")
      fi
    done
  fi
  if [[ ${#shells[@]} -gt 0 ]]; then
    shell_now="$(_login_shell)"
    shell_start="$(_cfg_setting shell)"
    if [[ -z $shell_start && " ${shells[*]} " == *" $shell_now "* ]]; then
      shell_start="$shell_now"
    fi
    shell_start="${shell_start:-zsh}"
    ui ""
    if _use_gum; then
      if ! shell_pick="$(_gum_pick_one "Login shell${shell_now:+ (now: $shell_now)} (keys below)" "$shell_start" "${shells[@]}")"; then
        ui "Cancelled; nothing changed."
        return 0
      fi
    else
      ui "Login shell${shell_now:+ (now: $shell_now)}:"
      for ((n = 0; n < ${#shells[@]}; n++)); do
        ui "$(printf '  %2d) %s' "$((n + 1))" "${shells[n]}")"
      done
      while true; do
        _ask "Shell number, Enter = $shell_start: "
        if [[ -z $ANSWER ]]; then
          shell_pick="$shell_start"
          break
        fi
        if [[ $ANSWER =~ ^[0-9]+$ && $ANSWER -ge 1 && $ANSWER -le ${#shells[@]} ]]; then
          shell_pick="${shells[ANSWER - 1]}"
          break
        fi
        ui "  a number from 1 to ${#shells[@]}"
      done
    fi
    for ((i = 0; i < ${#names[@]}; i++)); do
      if [[ ${names[i]} == "$shell_pick" ]]; then
        selected[i]=true
        required[i]=true
      fi
    done
  fi

  # Run order: priority: high, then required, then the rest.
  local -a order=()
  local pass
  for pass in high required rest; do
    for ((i = 0; i < ${#names[@]}; i++)); do
      case "$pass" in
        high) _tool_is_high "${names[i]}" || continue ;;
        required) { ! _tool_is_high "${names[i]}" && [[ ${required[i]} == true ]]; } || continue ;;
        rest) { ! _tool_is_high "${names[i]}" && [[ ${required[i]} != true ]]; } || continue ;;
      esac
      order+=("$i")
    done
  done

  # [3/12] in front of each result: the tools to link or unlink.
  local as total=0 step=0 at
  for i in "${order[@]}"; do
    if [[ ${selected[i]} == true || ${before[i]} == true ]]; then
      total=$((total + 1))
    fi
  done
  ui ""
  for i in "${order[@]}"; do
    name="${names[i]}"
    CHANGED=false
    if [[ ${selected[i]} == true || ${before[i]} == true ]]; then
      step=$((step + 1))
    fi
    at="[$step/$total]"
    if [[ ${selected[i]} == true ]]; then
      as=tools
      if [[ ${required[i]} == true ]]; then
        as=required
      fi
      if ! _link_tool "$name" "$as"; then
        ui "  $at $name: failed (see the messages above)"
        INTERACTIVE_FAILED=true
      elif [[ $CHANGED != true ]]; then
        ui "  $at $name: already installed and linked"
      elif [[ $DRY_RUN == true ]]; then
        ui "  $at Test: $(_tool_with_version "$name")"
      else
        ui "  $at $name: installed and linked ($(_tool_installed_version "$name"))"
      fi
    elif [[ ${before[i]} == true ]]; then
      if ! _unlink_tool "$name"; then
        ui "  $at $name: unlinking failed (see the messages above)"
        INTERACTIVE_FAILED=true
      elif [[ $DRY_RUN == true ]]; then
        ui "  $at Test: unlink $name"
      else
        ui "  $at $name: unlinked and removed"
      fi
    fi
  done

  # The theme, when another one was picked (theme-set hands off to
  # omarchy-theme-set on Omarchy).
  if [[ -n $theme_pick && $theme_pick != "$current_theme" ]]; then
    if [[ $DRY_RUN == true ]]; then
      ui "  Test: theme $theme_pick"
    elif theme_set --quiet "$theme_pick"; then
      ui "  theme: $theme_pick"
    else
      ui "  theme: switching to $theme_pick failed (see the messages above)"
      INTERACTIVE_FAILED=true
    fi
  fi

  # The login shell: saved in config.yml, then chsh when it isn't the
  # login shell yet (a failed chsh is a next step).
  if [[ -n $shell_pick ]]; then
    if ! _config_setting_set shell "$shell_pick"; then
      INTERACTIVE_FAILED=true
    elif [[ $shell_pick == "$shell_now" ]]; then
      ui "  shell: $shell_pick (already the login shell)"
    elif [[ $DRY_RUN == true ]]; then
      ui "  Test: login shell $shell_pick (chsh)"
    elif _shell_apply; then
      ui "  shell: $shell_pick is the login shell (log out and back in)"
    fi
  fi
}
