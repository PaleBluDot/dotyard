# The SSH config in the dotfiles repo: finds it, looks for a computer in it, and adds one.
#
# dotyard only adds lines at the end. It never changes or removes a line that is there.

# The SSH config, as a path in config/, such as ssh/config. Set by set_ssh_config_source.
SSH_CONFIG_SOURCE=""

# Finds the SSH config in the dotfiles repo: the file that is linked to ~/.ssh/config. The
# user can have given it another name in dotyard.conf. Needs a dotfiles repo.
set_ssh_config_source() {
  local source destination
  SSH_CONFIG_SOURCE="ssh/config"
  # Here first: inside < <(...) it would be read there, and forgotten again.
  load_manifest
  while IFS=$'\t' read -r source destination; do
    if [[ $destination == .ssh/config ]]; then
      SSH_CONFIG_SOURCE="$source"
    fi
  done < <(list_wanted_links ssh)
}

# Says whether the SSH config in the dotfiles repo has a computer. Only looks for the name
# itself: a line such as "Host *" doesn't count.
#   $1: the name
ssh_config_has_computer() {
  local config_file line word
  local -a names=()
  config_file="$(config_source_path "$SSH_CONFIG_SOURCE")"
  [[ -f $config_file && -r $config_file ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    trim_text "$line"
    # ssh also takes "host laptop", "Host=laptop" and quotes.
    if [[ $TRIMMED_TEXT != [Hh][Oo][Ss][Tt][[:space:]=]* ]]; then
      continue
    fi
    line="${TRIMMED_TEXT:4}"
    line="${line//[=\"]/ }"
    # read doesn't turn a * into file names.
    read -r -a names <<<"$line" || true
    for word in ${names[@]+"${names[@]}"}; do
      if [[ $word == "$1" ]]; then
        return 0
      fi
    done
  done <"$config_file"
  return 1
}

# Checks that the SSH config in the dotfiles repo can be changed, or made.
# Exit code: 1 when it can't, after saying why.
check_ssh_config_can_be_changed() {
  local config_file shown_file="config/$SSH_CONFIG_SOURCE"
  config_file="$(config_source_path "$SSH_CONFIG_SOURCE")"
  # A dotfiles repo can come from somebody else. Writing to a link changes another file.
  if [[ -L $config_file ]] || ! is_inside_dotfiles_repo "$(dirname "$config_file")"; then
    log error "$shown_file in your dotfiles repo is a link, or its folder is one; dotyard doesn't write through it"
    return 1
  fi
  if [[ -e $config_file && ! -f $config_file ]]; then
    log error "$shown_file in your dotfiles repo isn't a file"
    return 1
  fi
  # A new file in the repo would take the place of the user's own config at the next link.
  if [[ ! -e $config_file ]] && [[ -e $HOME/.ssh/config || -L $HOME/.ssh/config ]]; then
    log error "you have a ~/.ssh/config, but your dotfiles repo has none; copy it there first: mkdir -p \"$(dirname "$config_file")\" && cp ~/.ssh/config \"$config_file\""
    return 1
  fi
}

# Adds a block at the end of the SSH config in the dotfiles repo. The new file is made
# next to the old one and then moved over it.
#   $1: the block, without a line break at its end
# Exit code: 1 when it failed. The old file is then still the same.
add_to_ssh_config() {
  local config_file new_file
  config_file="$(config_source_path "$SSH_CONFIG_SOURCE")"
  if ! mkdir -p "$(dirname "$config_file")" || ! new_file="$(mktemp "$config_file.dotyard.XXXXXX")"; then
    log error "couldn't make a file next to config/$SSH_CONFIG_SOURCE in your dotfiles repo"
    return 1
  fi
  if ! print_ssh_config_with_block "$config_file" "$1" >"$new_file" ||
    ! set_permissions_like "$config_file" "$new_file" || ! mv -f "$new_file" "$config_file"; then
    rm -f "$new_file"
    log error "couldn't write config/$SSH_CONFIG_SOURCE in your dotfiles repo"
    return 1
  fi
}

# Prints the SSH config with a block after it.
#   $1: the full path of the config. It can be missing.
#   $2: the block
# Exit code: 1 when it failed.
print_ssh_config_with_block() {
  if [[ -s $1 ]]; then
    cat "$1" || return 1
    # A last line without a line break. $(...) drops a line break, so then it is empty.
    if [[ -n $(tail -c 1 "$1") ]]; then
      echo || return 1
    fi
    echo || return 1
  fi
  printf '%s\n' "$2"
}

# Gives a new file the permissions of the one that it replaces. mktemp makes a file that
# only the user can read.
#   $1: the full path of the old file. When it is missing, the new one gets 644.
#   $2: the full path of the new file
# Exit code: 1 when it failed.
set_permissions_like() {
  local permissions=644
  if [[ -f $1 ]]; then
    permissions="$(print_file_permissions "$1")" || return 1
  fi
  chmod "$permissions" "$2"
}

# Takes the block off again: puts back the first part of the SSH config.
#   $1: how many bytes the file had before
# Exit code: 1 when it failed, after saying so.
undo_add_to_ssh_config() {
  local config_file new_file
  config_file="$(config_source_path "$SSH_CONFIG_SOURCE")"
  if ! new_file="$(mktemp "$config_file.dotyard.XXXXXX")" || ! head -c "$1" "$config_file" >"$new_file" ||
    ! set_permissions_like "$config_file" "$new_file" || ! mv -f "$new_file" "$config_file"; then
    log error "couldn't take the new lines out of config/$SSH_CONFIG_SOURCE again; do that yourself, because ssh can't read them there"
    return 1
  fi
}
