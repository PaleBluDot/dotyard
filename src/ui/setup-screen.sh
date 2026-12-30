# The setup screen, where you choose the tools for this machine.
#
# show_setup_screen shows the lists, asks for confirmation, and then links and
# unlinks the tools that were picked.

# The interactive setup: every tool used on this platform. Step 1 picks
# the tools ([x] = in config.yml; required ones can't be switched off),
# step 2 which of them are required here. Then each picked tool is linked
# (install, link, hook) and each one switched off is unlinked (package and
# links removed).
INTERACTIVE_FAILED=false
show_setup_screen() {
  local -a names=() selected=() before=() required=()
  local name mark i n
  while IFS= read -r name; do
    tool_is_used_here "$name" || continue
    names+=("$name")
    if tool_is_in_config "$name"; then
      selected+=(true)
      before+=(true)
    else
      selected+=(false)
      before+=(false)
    fi
    if tool_is_required "$name"; then
      required+=(true)
    else
      required+=(false)
    fi
  done < <(list_manifest_tools)

  print_always ""
  if [[ ${#names[@]} -eq 0 ]]; then
    print_always "Tools: none for ${PLATFORM:-this platform} (add them to manifest.yml)"
    return 0
  fi

  # Step 1: the tools.
  if can_use_gum; then
    local -a rows=()
    local checked="" chosen row
    GUM_NAME_WIDTH=4
    for name in "${names[@]}"; do
      if [[ ${#name} -gt $GUM_NAME_WIDTH ]]; then
        GUM_NAME_WIDTH=${#name}
      fi
    done
    for ((i = 0; i < ${#names[@]}; i++)); do
      row="$(print_gum_row "${names[i]}" "$([[ ${required[i]} == true ]] && echo required)")"
      rows+=("$row")
      if [[ ${selected[i]} == true ]]; then
        checked="${checked:+$checked,}$row"
      fi
    done
    if ! chosen="$(pick_many_with_gum "Tools used here (keys below; required ones stay on)" "$checked" "${rows[@]}")"; then
      print_always "Cancelled; nothing changed."
      return 0
    fi
    for ((i = 0; i < ${#names[@]}; i++)); do
      if [[ $'\n'$chosen$'\n' == *$'\n'"${rows[i]}"$'\n'* ]]; then
        selected[i]=true
      elif [[ ${required[i]} == true ]]; then
        print_always "  ${names[i]} is required here; dotyard unlink --force ${names[i]} removes it."
        selected[i]=true
      else
        selected[i]=false
      fi
    done
  fi
  while ! can_use_gum; do
    print_always "Tools ([x] = used here, [R] = required here):"
    for ((i = 0; i < ${#names[@]}; i++)); do
      mark=" "
      if [[ ${required[i]} == true ]]; then
        mark="R"
      elif [[ ${selected[i]} == true ]]; then
        mark="x"
      fi
      print_always "$(printf '  %2d) [%s] %-16s %s' "$((i + 1))" "$mark" "${names[i]}" "$(describe_tool_state "${names[i]}")")"
    done
    ask_for_answer "Enter = continue, or numbers to switch on/off (a = all on): "
    if [[ -z $TYPED_ANSWER ]]; then
      break
    fi
    if [[ $TYPED_ANSWER == a || $TYPED_ANSWER == A ]]; then
      for ((i = 0; i < ${#names[@]}; i++)); do
        selected[i]=true
      done
    elif read_picked_numbers "$TYPED_ANSWER" "${#names[@]}"; then
      for n in "${PICKED_NUMBERS[@]}"; do
        if [[ ${required[n - 1]} == true ]]; then
          print_always "  ${names[n - 1]} is required here; dotyard unlink --force ${names[n - 1]} removes it."
        elif [[ ${selected[n - 1]} == true ]]; then
          selected[n - 1]=false
        else
          selected[n - 1]=true
        fi
      done
    fi
    print_always ""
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
    print_always ""
    if can_use_gum; then
      local -a req_rows=()
      local req_checked="" req_chosen
      for i in "${picked[@]}"; do
        req_rows+=("${names[i]}")
        if [[ ${required[i]} == true ]]; then
          req_checked="${req_checked:+$req_checked,}${names[i]}"
        fi
      done
      if ! req_chosen="$(pick_many_with_gum "Required here: unlink and this screen keep them (keys below)" "$req_checked" "${req_rows[@]}")"; then
        print_always "Cancelled; nothing changed."
        return 0
      fi
      for i in "${picked[@]}"; do
        if [[ $'\n'$req_chosen$'\n' == *$'\n'"${names[i]}"$'\n'* ]]; then
          required[i]=true
        elif [[ ${was_required[i]} == true ]]; then
          print_always "  ${names[i]} is already required; dotyard unlink --force ${names[i]} takes it off."
        else
          required[i]=false
        fi
      done
    fi
    while ! can_use_gum; do
      print_always "Required here ([R] = unlink and this screen keep it):"
      for ((n = 0; n < ${#picked[@]}; n++)); do
        i="${picked[n]}"
        mark=" "
        if [[ ${required[i]} == true ]]; then
          mark="R"
        fi
        print_always "$(printf '  %2d) [%s] %s' "$((n + 1))" "$mark" "${names[i]}")"
      done
      ask_for_answer "Enter = continue, or numbers to switch required on/off: "
      if [[ -z $TYPED_ANSWER ]]; then
        break
      fi
      if read_picked_numbers "$TYPED_ANSWER" "${#picked[@]}"; then
        for n in "${PICKED_NUMBERS[@]}"; do
          i="${picked[n - 1]}"
          if [[ ${was_required[i]} == true ]]; then
            print_always "  ${names[i]} is already required; dotyard unlink --force ${names[i]} takes it off."
          elif [[ ${required[i]} == true ]]; then
            required[i]=false
          else
            required[i]=true
          fi
        done
      fi
      print_always ""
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
    print_always ""
    if can_use_gum; then
      if ! theme_pick="$(pick_one_with_gum "Theme${current_theme:+ (now: $current_theme)} (keys below)" "$current_theme" "${themes[@]}")"; then
        print_always "Cancelled; nothing changed."
        return 0
      fi
    else
      print_always "Theme${current_theme:+ (now: $current_theme)}:"
      for ((n = 0; n < ${#themes[@]}; n++)); do
        print_always "$(printf '  %2d) %s' "$((n + 1))" "${themes[n]}")"
      done
      while true; do
        ask_for_answer "Theme number, Enter = keep ${current_theme:-as it is}: "
        if [[ -z $TYPED_ANSWER ]]; then
          break
        fi
        if [[ $TYPED_ANSWER =~ ^[0-9]+$ && $TYPED_ANSWER -ge 1 && $TYPED_ANSWER -le ${#themes[@]} ]]; then
          theme_pick="${themes[TYPED_ANSWER - 1]}"
          break
        fi
        print_always "  a number from 1 to ${#themes[@]}"
      done
    fi
  fi

  # Step 4: the login shell, asked once (settings.shell; --force asks
  # again). Starts on the one in config.yml, else the current login shell,
  # else zsh. The pick is linked and required here; chsh runs after the
  # tools.
  local -a shells=()
  local shell_now="" shell_start="" shell_pick=""
  if [[ $PLATFORM != windows && ( -z $(print_setting shell) || $FORCE == true ) ]]; then
    for name in $SUPPORTED_SHELLS; do
      if tool_is_used_here "$name"; then
        shells+=("$name")
      fi
    done
  fi
  if [[ ${#shells[@]} -gt 0 ]]; then
    shell_now="$(print_login_shell)"
    shell_start="$(print_setting shell)"
    if [[ -z $shell_start && " ${shells[*]} " == *" $shell_now "* ]]; then
      shell_start="$shell_now"
    fi
    shell_start="${shell_start:-zsh}"
    print_always ""
    if can_use_gum; then
      if ! shell_pick="$(pick_one_with_gum "Login shell${shell_now:+ (now: $shell_now)} (keys below)" "$shell_start" "${shells[@]}")"; then
        print_always "Cancelled; nothing changed."
        return 0
      fi
    else
      print_always "Login shell${shell_now:+ (now: $shell_now)}:"
      for ((n = 0; n < ${#shells[@]}; n++)); do
        print_always "$(printf '  %2d) %s' "$((n + 1))" "${shells[n]}")"
      done
      while true; do
        ask_for_answer "Shell number, Enter = $shell_start: "
        if [[ -z $TYPED_ANSWER ]]; then
          shell_pick="$shell_start"
          break
        fi
        if [[ $TYPED_ANSWER =~ ^[0-9]+$ && $TYPED_ANSWER -ge 1 && $TYPED_ANSWER -le ${#shells[@]} ]]; then
          shell_pick="${shells[TYPED_ANSWER - 1]}"
          break
        fi
        print_always "  a number from 1 to ${#shells[@]}"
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
        high) tool_has_high_priority "${names[i]}" || continue ;;
        required) { ! tool_has_high_priority "${names[i]}" && [[ ${required[i]} == true ]]; } || continue ;;
        rest) { ! tool_has_high_priority "${names[i]}" && [[ ${required[i]} != true ]]; } || continue ;;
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
  print_always ""
  for i in "${order[@]}"; do
    name="${names[i]}"
    SOMETHING_CHANGED=false
    if [[ ${selected[i]} == true || ${before[i]} == true ]]; then
      step=$((step + 1))
    fi
    at="[$step/$total]"
    if [[ ${selected[i]} == true ]]; then
      as=tools
      if [[ ${required[i]} == true ]]; then
        as=required
      fi
      if ! set_up_tool "$name" "$as"; then
        print_always "  $at $name: failed (see the messages above)"
        INTERACTIVE_FAILED=true
      elif [[ $SOMETHING_CHANGED != true ]]; then
        print_always "  $at $name: already installed and linked"
      elif [[ $DRY_RUN == true ]]; then
        print_always "  $at Test: $(print_tool_with_version "$name")"
      else
        print_always "  $at $name: installed and linked ($(print_installed_version "$name"))"
      fi
    elif [[ ${before[i]} == true ]]; then
      if ! take_down_tool "$name"; then
        print_always "  $at $name: unlinking failed (see the messages above)"
        INTERACTIVE_FAILED=true
      elif [[ $DRY_RUN == true ]]; then
        print_always "  $at Test: unlink $name"
      else
        print_always "  $at $name: unlinked and removed"
      fi
    fi
  done

  # The theme, when another one was picked (theme-set hands off to
  # omarchy-theme-set on Omarchy).
  if [[ -n $theme_pick && $theme_pick != "$current_theme" ]]; then
    if [[ $DRY_RUN == true ]]; then
      print_always "  Test: theme $theme_pick"
    elif theme_set --quiet "$theme_pick"; then
      print_always "  theme: $theme_pick"
    else
      print_always "  theme: switching to $theme_pick failed (see the messages above)"
      INTERACTIVE_FAILED=true
    fi
  fi

  # The login shell: saved in config.yml, then chsh when it isn't the
  # login shell yet (a failed chsh is a next step).
  if [[ -n $shell_pick ]]; then
    if ! save_setting shell "$shell_pick"; then
      INTERACTIVE_FAILED=true
    elif [[ $shell_pick == "$shell_now" ]]; then
      print_always "  shell: $shell_pick (already the login shell)"
    elif [[ $DRY_RUN == true ]]; then
      print_always "  Test: login shell $shell_pick (chsh)"
    elif change_login_shell; then
      print_always "  shell: $shell_pick is the login shell (log out and back in)"
    fi
  fi
}
