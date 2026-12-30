# The sections with a package manager in front of each line: [[package]] and
# [[command]] of a manifest, and [[packages]] of dotyard.conf.

# Checks one line of [[package]]: package manager = one or more names, or a -.
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_package() {
  if list_has_word "$CONF_PACKAGE_MANAGERS" "$LINE_KEY"; then
    find_package_mistake
  else
    set_unknown_key_mistake "$1" "$CONF_PACKAGE_MANAGERS"
  fi
}

# Checks one line of [[packages]], the extra packages of this machine. It is as in
# [[package]], but without mise and without a -.
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_packages() {
  if [[ $LINE_KEY == mise ]]; then
    # "mise use --global" writes in mise's own config, which can be a link into the
    # dotfiles repo. Then every machine with that repo would get the package.
    LINE_MISTAKE="mise can't be in [[packages]]: it writes its list in its own config, which other machines can share"
  elif [[ $LINE_VALUE == - ]] && list_has_word "$CONF_PACKAGE_MANAGERS" "$LINE_KEY"; then
    LINE_MISTAKE="- isn't the name of a package"
  else
    check_line_of_section_package "$1"
  fi
}

# Checks one line of [[command]]: package manager = the name of the command.
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_command() {
  if list_has_word "$CONF_PACKAGE_MANAGERS" "$LINE_KEY"; then
    find_command_name_mistake
  else
    set_unknown_key_mistake "$1" "$CONF_PACKAGE_MANAGERS"
  fi
}

# Looks for a wrong package in LINE_VALUE: one or more names, or only a - for a part
# of the system. LINE_KEY is the package manager. check_package_names uses this too,
# for a name that isn't from a file. Sets LINE_MISTAKE when there is one.
find_package_mistake() {
  local package_name
  local -a package_names
  if [[ $LINE_VALUE == - ]]; then
    return 0
  fi
  # One array item per word, as in find_platform_mistake.
  read -r -a package_names <<<"$LINE_VALUE"
  for package_name in "${package_names[@]}"; do
    find_package_name_mistake "$LINE_KEY" "$package_name"
    if [[ -n $LINE_MISTAKE ]]; then
      return 0
    fi
  done
}
