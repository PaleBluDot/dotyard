# Doctor's checks for the fonts in [[fonts]] and the user's own repos in [[repos]] of
# dotyard.conf, and their repairs.
#
# packages/install-fonts.sh installs the fonts, and link/clone-own-repos.sh clones the
# repos. Both are also what dotyard link uses.

# ─── The fonts ──────────────────────────────────────────────────────────

# Why a font can't be installed now, and what to do. Empty when it may work. Set by
# set_font_problem.
FONT_PROBLEM=""

# Checks that the fonts in dotyard.conf are installed. Says nothing when it has none.
check_fonts() {
  local reason font_name missing_fonts
  # A repair adds to this list and writes it again. Without a dotfiles repo, nothing has
  # read it yet, and what dotyard installed before would be forgotten.
  load_remembered_packages
  load_machine_config
  # With a mistake in dotyard.conf, it isn't sure which fonts belong here.
  if [[ $CONFIG_HAS_MISTAKES == true || -z $WANTED_NERD_FONTS ]]; then
    return 0
  fi
  reason="$(print_reason_for_no_fonts)"
  if [[ -n $reason ]]; then
    log info "fonts: not used, because $reason"
    return 0
  fi
  load_installed_font_files
  missing_fonts="$(list_missing_fonts)"
  if [[ -z $missing_fonts ]]; then
    report_passed_check "fonts: all installed"
    return 0
  fi
  while IFS= read -r font_name; do
    report_missing_font "$font_name"
  done <<<"$missing_fonts"
}

# Reports a font that isn't installed: as something to repair, or as something for the
# user when the repair can't work now.
#   $1: the font
report_missing_font() {
  local font_name="$1" repair_text="font $1: download it from Nerd Fonts"
  set_font_problem "$font_name"
  if [[ -n $FONT_PROBLEM ]]; then
    report_failed_check "font $font_name: not installed, and $FONT_PROBLEM, then run: dotyard doctor fix"
    return 0
  fi
  # This also sets FONT_PACKAGE.
  if font_has_package_here "$font_name"; then
    repair_text="font $font_name: install $FONT_PACKAGE with $PKG_MANAGER"
  elif xz_is_missing; then
    repair_text+=", and first install $(print_xz_package) with $PKG_MANAGER to unpack it"
  fi
  report_repairable_problem "font $font_name: not installed" "$repair_text" repair_missing_font "$font_name"
}

# Sets FONT_PROBLEM.
#   $1: the font
set_font_problem() {
  local font_folder program
  FONT_PROBLEM=""
  if ! font_has_package_here "$1"; then
    font_folder="$(print_downloaded_fonts_folder)/$1"
    if font_folder_belongs_to_dotfiles_repo "$1"; then
      FONT_PROBLEM="$(shorten_home_path "$(dirname "$font_folder")") is in your dotfiles repo; add that folder to .gitignore there"
      return 0
    fi
    if [[ -e $font_folder || -L $font_folder ]]; then
      FONT_PROBLEM="$(shorten_home_path "$font_folder") is in the way; move it away"
      return 0
    fi
    for program in curl tar; do
      if ! command -v "$program" >/dev/null 2>&1; then
        FONT_PROBLEM="downloading it needs $program; install $program"
        return 0
      fi
    done
  fi
  if font_needs_root "$1"; then
    set_install_problem "$PKG_MANAGER"
    FONT_PROBLEM="$INSTALL_PROBLEM"
  elif network_is_off; then
    FONT_PROBLEM="this computer has no network; connect it"
  fi
}

# Installs one font.
#   $1: the font
# Exit code: 1 when it failed.
repair_missing_font() {
  FAILED_FONTS=""
  install_missing_fonts "$1"
  [[ -z $FAILED_FONTS ]]
}

# ─── The user's own repos ───────────────────────────────────────────────

# true once a repair couldn't reach a server. The other repos are then not tried: without
# a network, each one can take minutes to fail.
REPO_SERVER_IS_UNREACHABLE=false

# Checks that the repos in dotyard.conf are cloned. Says nothing when it has none.
check_own_repos() {
  local address destination shown_folder all_are_cloned=true
  load_machine_config
  # With a mistake in dotyard.conf, it isn't sure which repos belong here.
  if [[ $CONFIG_HAS_MISTAKES == true || -z $OWN_REPOS ]]; then
    return 0
  fi
  while IFS="$CONF_SEPARATOR" read -r address destination; do
    if [[ -z $address ]]; then
      continue
    fi
    expand_home_folder "$destination"
    shown_folder="$(shorten_home_path "$FULL_PATH")"
    # Without git nobody knows which repo this is. check_git reports that git is missing.
    if [[ -e $FULL_PATH/.git ]] && ! command -v git >/dev/null 2>&1; then
      all_are_cloned=false
      continue
    fi
    set_own_repo_state "$address" "$FULL_PATH"
    case "$OWN_REPO_STATE" in
      cloned) continue ;;
      absent) report_missing_own_repo "$address" "$FULL_PATH" "$shown_folder" ;;
      # There can be work of the user in these two, so only the user can solve them.
      incomplete) report_failed_check "$(print_incomplete_repo_message "$address" "$shown_folder")" ;;
      in-the-way) report_failed_check "repo $address: $shown_folder is something else; move it, or choose another folder in [[repos]]" ;;
    esac
    all_are_cloned=false
  done <<<"$OWN_REPOS"
  if [[ $all_are_cloned == true ]]; then
    report_passed_check "repos: all cloned"
  fi
}

# Reports a repo that isn't there: as something to repair, or as something for the user
# when the repair can't work now.
#   $1: owner/repo or the git address
#   $2: the full path of the folder
#   $3: the same folder, as shown to the user
report_missing_own_repo() {
  local address="$1" folder="$2" shown_folder="$3"
  if own_repo_folder_is_in_dotfiles_repo "$folder"; then
    report_failed_check "repo $address: $shown_folder is in your dotfiles repo; choose another folder in [[repos]]"
  # git can be in the list of repairs already. It is then installed before the clone.
  elif ! command -v git >/dev/null 2>&1 && ! list_has_word "${REPAIR_FUNCTIONS[*]-}" repair_missing_git; then
    report_failed_check "repo $address: not in $shown_folder yet, and git isn't installed; install git, then run: dotyard doctor fix"
  elif network_is_off; then
    report_failed_check "repo $address: not in $shown_folder yet, and this computer has no network; connect it, then run: dotyard doctor fix"
  else
    report_repairable_problem "repo $address: not in $shown_folder yet" \
      "repo $address: clone it into $shown_folder" repair_missing_own_repo "$address" "$folder"
  fi
}

# Clones one repo.
#   $1: owner/repo or the git address
#   $2: the full path of the folder
# Exit code: 1 when it failed, or wasn't tried because of the network.
repair_missing_own_repo() {
  local exit_code=0
  if [[ $REPO_SERVER_IS_UNREACHABLE == true ]]; then
    return 1
  fi
  clone_own_repo "$1" "$2" || exit_code=$?
  if [[ $exit_code -eq 2 ]]; then
    REPO_SERVER_IS_UNREACHABLE=true
  fi
  [[ $exit_code -eq 0 ]]
}
