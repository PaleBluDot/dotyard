# The gen-completions command: prints a completion script for bash, zsh or fish.
#
# Everything in the scripts comes from core/command-table.sh. The names of the
# tools aren't in them: the script asks "dotyard list tools" each time, so new
# tools show up by themselves.

# Prints a text in single quotes, for a line of shell code. A single quote in it
# becomes '\'', which bash, zsh and fish all understand.
#   $1: the text
print_quoted() {
  local single_quote="'" escaped_quote="'\\''"
  printf "'%s'" "${1//$single_quote/$escaped_quote}"
}

# Prints the shell command that lists what can come next, one per line. It works
# in bash, zsh and fish.
#   $1: the "choices" field of a command, but not none or folders: those are
#       different in every shell. Or the names of all commands, with a space
#       between, for when there is no command on the line yet.
print_choices_command() {
  case "$1" in
    tools) echo "dotyard list tools 2>/dev/null" ;;
    fix-and-tools) echo "echo fix; dotyard list tools 2>/dev/null" ;;
    # A link in ~/.config was already added, so only real folders. And only names that a
    # tool can have, as in tool_name_is_valid: Bash puts a name on the command line as it
    # is, so with Enter it would run a command that is in the name.
    config-folders) echo "find ~/.config/ -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed -n -e '/-$/d' -e 's|.*/\\([A-Za-z0-9_][A-Za-z0-9._-]*\\)$|\\1|p'" ;;
    *) echo "printf '%s\\n' $1" ;;
  esac
}

# Prints the long form of the flags for a command, with a space between: its own
# and the ones that work for every command.
#   $1: the "flags" field of the command
print_flags_to_complete() {
  echo "${1:+$1 }--verbose --help"
}

# Prints the long form of all flags, with a space between.
print_all_flags() {
  print_flag_table | cut -d '|' -f 2 | paste -sd ' ' -
}

# Prints the completion script for bash. It also works in Bash 3.2, and without
# the bash-completion package.
print_bash_completions() {
  local group name arguments choices flags summary
  cat <<'EOF'
# Completions of dotyard for bash. Made by: dotyard gen-completions bash

# Prints what can come next, one per line.
#   $1: the command on the line, or nothing when there is none yet
#   $2: the word that is being typed
_dotyard_list_choices() {
  if [[ $2 == -* ]]; then
    case "$1" in
EOF
  printf "      '') printf '%%s\\\\n' %s ;;\n" "$(print_all_flags)"
  while IFS='|' read -r group name arguments choices flags summary; do
    printf "      %s) printf '%%s\\\\n' %s ;;\n" "$name" "$(print_flags_to_complete "$flags")"
  done < <(print_command_table)
  cat <<'EOF'
    esac
    return
  fi
  case "$1" in
EOF
  printf "    '') %s ;;\n" "$(print_choices_command "$(list_commands | paste -sd ' ' -)")"
  while IFS='|' read -r group name arguments choices flags summary; do
    case "$choices" in
      # Bash finds the folders itself, see "complete" below.
      none | folders) ;;
      *) printf '    %s) %s ;;\n' "$name" "$(print_choices_command "$choices")" ;;
    esac
  done < <(print_command_table)
  printf '    config-setting) %s ;;\n' "$(print_choices_command "$CONF_SETTINGS")"
  cat <<'EOF'
  esac
}

# Fills COMPREPLY. Bash calls this when Tab is pressed.
_dotyard() {
  local current_word="${COMP_WORDS[COMP_CWORD]}" command_name="" position choice
  COMPREPLY=()
  # A folder comes after --path. With nothing in COMPREPLY, Bash offers folders.
  if [[ ${COMP_WORDS[COMP_CWORD - 1]} == --path ]]; then
    return
  fi
  # The first word that isn't a flag is the command.
  for ((position = 1; position < COMP_CWORD; position++)); do
    if [[ ${COMP_WORDS[position]} != -* ]]; then
      command_name="${COMP_WORDS[position]}"
      break
    fi
  done
  # After "config get" and "config set" comes the name of a setting.
  if [[ $command_name == config && ${COMP_WORDS[COMP_CWORD - 1]} == [gs]et && $current_word != -* ]]; then
    command_name="config-setting"
  fi
  # Offer folders only for the commands that take one. Bash 3.2 has no compopt,
  # so there folders are offered whenever nothing else matches.
  case "$command_name" in
EOF
  while IFS='|' read -r group name arguments choices flags summary; do
    if [[ $choices == folders ]]; then
      printf '    %s) ;;\n' "$name"
    fi
  done < <(print_command_table)
  cat <<'EOF'
    *) compopt +o dirnames 2>/dev/null || true ;;
  esac
  while IFS= read -r choice; do
    if [[ $choice == "$current_word"* ]]; then
      COMPREPLY+=("$choice")
    fi
  done < <(_dotyard_list_choices "$command_name" "$current_word")
}

# dirnames: when COMPREPLY stays empty, Bash offers folders. It also puts a \ in
# front of the spaces in their names.
complete -o dirnames -F _dotyard dotyard
EOF
}

# Prints the flags as items of a zsh list, one per line: '--force:what it does'
#   $@: the long form of the flags
print_zsh_flag_items() {
  local wanted_flags=" $* " short_flag long_flag summary
  while IFS='|' read -r short_flag long_flag summary; do
    if [[ $wanted_flags == *" $long_flag "* ]]; then
      printf '        %s\n' "$(print_quoted "$long_flag:$summary")"
    fi
  done < <(print_flag_table)
}

# Prints the completion script for zsh. It works both as a file called _dotyard
# in a folder of $fpath, and with source.
print_zsh_completions() {
  local group name arguments choices flags summary
  cat <<'EOF'
#compdef dotyard
# Completions of dotyard for zsh. Made by: dotyard gen-completions zsh

_dotyard() {
  local command_name="" word
  local -a commands flags choices
  # The first word that isn't a flag is the command.
  for word in "${(@)words[2,CURRENT-1]}"; do
    if [[ -n $word && $word != -* ]]; then
      command_name="$word"
      break
    fi
  done

  # After "config get" and "config set" comes the name of a setting.
  if [[ $command_name == config && ${words[CURRENT-1]} == [gs]et && $PREFIX != -* ]]; then
    command_name="config-setting"
  fi

  if [[ $PREFIX == -* ]]; then
    case "$command_name" in
EOF
  # shellcheck disable=SC2046  # one argument for each flag
  printf "      '') flags=(\n%s\n      ) ;;\n" "$(print_zsh_flag_items $(print_all_flags))"
  while IFS='|' read -r group name arguments choices flags summary; do
    # shellcheck disable=SC2046  # one argument for each flag
    printf '      %s) flags=(\n%s\n      ) ;;\n' "$name" \
      "$(print_zsh_flag_items $(print_flags_to_complete "$flags"))"
  done < <(print_command_table)
  cat <<'EOF'
    esac
    _describe -o flag flags
    return
  fi

  case "$command_name" in
    '')
      commands=(
EOF
  while IFS='|' read -r group name arguments choices flags summary; do
    printf '        %s\n' "$(print_quoted "$name:$summary")"
  done < <(print_command_table)
  cat <<'EOF'
      )
      _describe command commands
      return
      ;;
EOF
  while IFS='|' read -r group name arguments choices flags summary; do
    case "$choices" in
      none) ;;
      folders) printf '    %s) _files -/; return ;;\n' "$name" ;;
      *) printf '    %s) choices=(${(f)"$(%s)"}) ;;\n' "$name" "$(print_choices_command "$choices")" ;;
    esac
  done < <(print_command_table)
  printf '    config-setting) choices=(${(f)"$(%s)"}) ;;\n' "$(print_choices_command "$CONF_SETTINGS")"
  cat <<'EOF'
  esac
  compadd -a choices
}

# As a file in $fpath, zsh runs this file as the function. With source, the
# function still has to be connected to the command.
if [[ $funcstack[1] == _dotyard ]]; then
  _dotyard "$@"
else
  compdef _dotyard dotyard
fi
EOF
}

# Prints the fish lines for one flag.
#   $1: the long form of the flag
#   $2: the condition, as fish code. Without one, it is always offered.
print_fish_flag() {
  local short_flag long_flag summary
  while IFS='|' read -r short_flag long_flag summary; do
    if [[ $long_flag == "$1" ]]; then
      printf 'complete -c dotyard%s%s -l %s -d %s\n' "${2:+ -n $(print_quoted "${2:-}")}" \
        "${short_flag:+ -s ${short_flag#-}}" "${long_flag#--}" "$(print_quoted "$summary")"
    fi
  done < <(print_flag_table)
}

# Prints the completion script for fish.
print_fish_completions() {
  local group name arguments choices flags summary flag condition
  cat <<'EOF'
# Completions of dotyard for fish. Made by: dotyard gen-completions fish

# Says whether this is the command on the line: the first word that isn't a flag.
# An empty name asks whether there is no command yet.
function __dotyard_command_is
    set -l words (commandline -opc)
    set -e words[1]
    set -l command_name ""
    for word in $words
        if not string match -q -- '-*' $word
            set command_name $word
            break
        end
    end
    test "$command_name" = "$argv[1]"
end

# Says whether the name of a setting comes next: after "config get" and "config set".
function __dotyard_needs_setting_name
    __dotyard_command_is config
    and string match -qr '^(get|set)$' -- (commandline -opc)[-1]
end

# Offer no files, unless a line below does.
complete -c dotyard -f
EOF
  for flag in --verbose --help --version; do
    print_fish_flag "$flag" ""
  done
  while IFS='|' read -r group name arguments choices flags summary; do
    condition="__dotyard_command_is $name"
    printf "\ncomplete -c dotyard -n '__dotyard_command_is \"\"' -a %s -d %s\n" "$name" "$(print_quoted "$summary")"
    # Not quoted on purpose: one flag at a time.
    for flag in $flags; do
      print_fish_flag "$flag" "$condition"
    done
    # config is the only command with something else to offer for its second word.
    if [[ $name == config ]]; then
      printf "complete -c dotyard -n '%s; and not __dotyard_needs_setting_name' -a '%s'\n" "$condition" "$choices"
      printf "complete -c dotyard -n '__dotyard_needs_setting_name' -a '%s'\n" "$CONF_SETTINGS"
      continue
    fi
    case "$choices" in
      none) ;;
      folders) printf "complete -c dotyard -n '%s' -a '(__fish_complete_directories)'\n" "$condition" ;;
      *) printf "complete -c dotyard -n '%s' -a %s\n" "$condition" "$(print_quoted "($(print_choices_command "$choices"))")" ;;
    esac
  done < <(print_command_table)
}

# Runs dotyard gen-completions.
#   $1: bash, zsh or fish
# Exit code: 2 for wrong arguments.
cmd_gen_completions() {
  if [[ $# -ne 1 ]]; then
    log error "usage: dotyard gen-completions bash|zsh|fish"
    exit 2
  fi
  case "$1" in
    bash) print_bash_completions ;;
    zsh) print_zsh_completions ;;
    fish) print_fish_completions ;;
    *)
      log error "no completions for: $1 (use bash, zsh or fish)"
      exit 2
      ;;
  esac
}
