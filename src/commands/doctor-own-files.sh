# Doctor's checks for dotyard's own files: who can change them, the dotyard command, and
# the file that says how git signs.

# ─── Permissions ────────────────────────────────────────────────────────

# Checks who can change dotyard's settings and the hooks folder. The log isn't here:
# every run of dotyard makes it private.
check_own_permissions() {
  # check-hook-file.sh refuses to run a hook from a folder that others can write to.
  check_permissions_of "$CONFIG_DIR" go-w
  check_permissions_of "$HOOKS_DIR" go-w
  # Not the group: with some systems' defaults, a new file is writable for the user's
  # own group.
  check_permissions_of "$DOTYARD_CONFIG" o-w
}

# Checks the permissions of one file or folder of dotyard. One that isn't there is fine,
# and so is a link: what it leads to can be something else than dotyard's own.
#   $1: the full path
#   $2: what others may not have: go-w, o-w or go-rwx, as chmod takes it
check_permissions_of() {
  local path="$1" chmod_mode="$2" shown_path listing permissions problem=""
  shown_path="$(shorten_home_path "$path")"
  # Git Bash on Windows only pretends to have these permissions.
  if [[ ! -e $path || -L $path || $DOTYARD_OS == windows ]]; then
    return 0
  fi
  if [[ ! -O $path ]]; then
    report_failed_check "$shown_path: belongs to another user; make it yours with: sudo chown $(id -un) $shown_path"
    return 0
  fi
  listing="$(list_permissions "$path")" || return 0
  # For example -rw-r--r--: the kind of file, then three letters each for the user, the
  # group and everyone else.
  permissions="${listing%% *}"
  case "$chmod_mode" in
    go-w)
      if [[ ${permissions:5:1} == w || ${permissions:8:1} == w ]]; then
        problem="others can change it"
      fi
      ;;
    o-w)
      if [[ ${permissions:8:1} == w ]]; then
        problem="everyone can change it"
      fi
      ;;
    go-rwx)
      if [[ ${permissions:4:6} != ------ ]]; then
        problem="others can open it, and it has secrets in it"
      fi
      ;;
  esac
  if [[ -n $problem ]]; then
    report_repairable_problem "$shown_path: $problem" "make $shown_path only yours (chmod $chmod_mode)" \
      repair_permissions "$path" "$chmod_mode"
  fi
}

# Takes rights away from others.
#   $1: the full path
#   $2: the change, as chmod takes it
# Exit code: 1 when it failed.
repair_permissions() {
  run_cmd chmod "$2" "$1"
}

# ─── The dotyard command ────────────────────────────────────────────────

# Checks the link of the dotyard command, and whether its folder is on PATH.
check_dotyard_command_link() {
  local state link_target shown_link
  if ! dotfiles_repo_is_there; then
    return 0
  fi
  # A package has its own command, so no link and no PATH hint. The link would also
  # break: Homebrew's folder has the version in it, and goes with an update.
  if [[ $(print_installation_kind) == package ]]; then
    report_passed_check "dotyard command: from a package, $(shorten_home_path "$DOTYARD_FOLDER")/dotyard"
    return 0
  fi
  shown_link="$(shorten_home_path "$DOTYARD_COMMAND_LINK")"
  state="$(print_link_state "$DOTYARD_FOLDER/dotyard" "$DOTYARD_COMMAND_LINK")"
  link_target="$(readlink "$DOTYARD_COMMAND_LINK" || true)"
  if link_state_is_good "$state"; then
    report_passed_check "dotyard command: $shown_link"
  elif [[ $state == missing ]]; then
    report_repairable_problem "dotyard command: $shown_link isn't there" \
      "make the dotyard command, $shown_link" repair_command_link
  elif [[ $state == broken && $link_target == */dotyard ]]; then
    report_repairable_problem "dotyard command: $shown_link leads to $link_target, which is gone" \
      "make the dotyard command, $shown_link, again" repair_command_link
  else
    # It can be another dotyard, or something of the user's own.
    report_failed_check "dotyard command: $shown_link isn't this dotyard ($(describe_link_state "$state" "$DOTYARD_COMMAND_LINK")); when you don't need it, move it away and run: dotyard doctor fix"
  fi
  check_command_folder_on_path
}

# Makes the link of the dotyard command.
# Exit code: 1 when it isn't in place afterwards.
repair_command_link() {
  create_symlink dotyard "$DOTYARD_FOLDER/dotyard" "${DOTYARD_COMMAND_LINK#"$HOME"/}"
}

# ─── Signing with git ───────────────────────────────────────────────────

# Checks local.gitconfig, which dotyard writes for the way this machine signs commits.
# Only for a repo whose gitconfig includes that file. See setup/git-signing.sh.
check_git_signing_config() {
  local program_path signing_config shown_file="config/git/local.gitconfig"
  local config_file="$DOTYARD_REPO/$shown_file"
  if ! grep -qs "local\.gitconfig" "$DOTYARD_REPO/config/git/gitconfig" "$DOTYARD_REPO/config/git/config"; then
    return 0
  fi
  program_path="$(print_op_ssh_sign_path)"
  if [[ -n $program_path ]]; then
    signing_config="$(print_op_signing_config "$program_path")"
  elif git_signs_through_ssh_agent; then
    signing_config="$(print_agent_signing_config)"
  else
    log warn "git signing: 1Password's op-ssh-sign isn't installed here, so commits can't be signed until it is"
    return 0
  fi
  # Before the file is read. It reports what is wrong itself.
  check_signing_config_can_be_written "$config_file" "$shown_file" || return 0
  if [[ -f $config_file && $(cat "$config_file") == "$signing_config" ]]; then
    report_passed_check "git signing: $shown_file is up to date"
  elif ! signing_config_may_be_replaced "$config_file"; then
    explain_own_signing_config "$config_file" "$shown_file"
  else
    report_repairable_problem "git signing: $shown_file in the dotfiles repo is missing or not right for this machine" \
      "write $shown_file in the dotfiles repo, for signing with git" repair_git_signing_config
  fi
}

# Writes local.gitconfig.
# Exit code: 1 when it can't be written.
repair_git_signing_config() {
  set_up_git_signing
}
