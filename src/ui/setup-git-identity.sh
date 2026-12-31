# The step of the setup screen for git: your name and email, which git puts in every commit.
# Without them, git refuses to commit on a new computer.
#
# The questions only come for what git doesn't know yet, and what the dotfiles repo doesn't
# bring either. The answers go in git's own config in the home folder, never in the dotfiles
# repo: another computer can need another email.
#
# This also makes the first commit of a repo that dotyard init has just made, because that
# needs the name and email.

# What the user typed. Empty when there was no question, or no answer.
PICKED_GIT_NAME=""
PICKED_GIT_EMAIL=""

# Says whether git knows a setting on this machine.
#   $1: the setting, such as user.name
git_knows_setting() {
  # -C: the folder that dotyard runs in can be a repo with a name of its own.
  [[ -n $(safe_git -C / config --get "$1" 2>/dev/null) ]]
}

# Says whether the gitconfig that comes with the picked tools has a setting. It isn't
# linked yet at this moment, so git doesn't know it.
#   $1: the setting, such as user.name
picked_gitconfig_has_setting() {
  local index source source_path
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_TOOLS[index]} != git || ${SETUP_IS_SELECTED[index]} != true ]]; then
      continue
    fi
    while IFS=$'\t' read -r source _; do
      source_path="$DOTYARD_REPO/config/$source"
      # A link to the whole folder: git reads the file config in it.
      if [[ -d $source_path ]]; then
        source_path="$source_path/config"
      fi
      # The other files of git, such as ignore, aren't configs. git then only fails.
      if [[ -f $source_path && -n $(safe_git -C / config --file "$source_path" --includes --get "$1" 2>/dev/null) ]]; then
        return 0
      fi
    done < <(list_tool_links git)
  done
  return 1
}

# Says whether the user has to be asked for a setting.
#   $1: the setting, such as user.name
git_setting_is_missing() {
  ! git_knows_setting "$1" && ! picked_gitconfig_has_setting "$1"
}

# Asks for the name and the email, each only when it is missing. Enter skips one.
# Exit code: 1 when the user wants to leave.
pick_git_identity() {
  local name_is_missing=false email_is_missing=false
  PICKED_GIT_NAME=""
  PICKED_GIT_EMAIL=""
  if ! git_works; then
    return 0
  fi
  if git_setting_is_missing user.name; then
    name_is_missing=true
  fi
  if git_setting_is_missing user.email; then
    email_is_missing=true
  fi
  if [[ $name_is_missing != true && $email_is_missing != true ]]; then
    return 0
  fi
  print_on_terminal ""
  print_on_terminal "git puts your name and email in every commit (Enter = skip, q = leave)."
  if [[ $name_is_missing == true ]]; then
    ask_for_answer "Your name for git: "
    if answer_means_leave; then
      return 1
    fi
    PICKED_GIT_NAME="$TYPED_ANSWER"
  fi
  while [[ $email_is_missing == true ]]; do
    ask_for_answer "Your email for git: "
    if answer_means_leave; then
      return 1
    fi
    if [[ -z $TYPED_ANSWER || $TYPED_ANSWER =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]]; then
      PICKED_GIT_EMAIL="$TYPED_ANSWER"
      return 0
    fi
    print_on_terminal "  that isn't an email address"
  done
}

# Prints the lines about git's name and email in the summary.
print_git_identity_plan() {
  print_setup_plan_line "your name for git" "$PICKED_GIT_NAME"
  print_setup_plan_line "your email for git" "$PICKED_GIT_EMAIL"
}

# Says whether setup chooses how git signs on this machine: git is picked, the gitconfig in
# the dotfiles repo asks for it, and there is something here to sign with. See
# setup/git-signing.sh.
picked_git_can_sign() {
  local index
  gitconfig_includes_signing_config || return 1
  [[ -n $(print_op_ssh_sign_path) ]] || git_signs_through_ssh_agent || return 1
  for ((index = 0; index < ${#SETUP_TOOLS[@]}; index++)); do
    if [[ ${SETUP_TOOLS[index]} == git ]]; then
      [[ ${SETUP_IS_SELECTED[index]} == true ]]
      return
    fi
  done
  return 1
}

# Prints the line about signing in the summary, when its file isn't there yet.
print_git_signing_plan() {
  if [[ ! -e $DOTYARD_REPO/config/git/local.gitconfig ]] && picked_git_can_sign; then
    print_setup_plan_line "git signing" "for this machine, in config/git/local.gitconfig"
  fi
}

# Prints the config file for the name and email: the one that git itself would write to,
# unless that is a link or in a linked folder, because git would then write in the dotfiles
# repo. git reads both files.
# Exit code: 1 when neither can be used.
print_git_identity_file() {
  local config_file home_file="$HOME/.gitconfig"
  local other_file="${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
  local -a config_files=("$home_file" "$other_file")
  # git's own rule.
  if [[ ! -e $home_file && -f $other_file ]]; then
    config_files=("$other_file" "$home_file")
  fi
  for config_file in "${config_files[@]}"; do
    if [[ ! -L $config_file ]] && ! is_inside_dotfiles_repo "$config_file"; then
      echo "$config_file"
      return 0
    fi
  done
  return 1
}

# Writes one setting to git's config, when there was an answer.
#   $1: the setting, such as user.name
#   $2: the answer
# Exit code: 1 when it can't be written.
save_git_setting() {
  local config_file
  if [[ -z $2 ]]; then
    return 0
  fi
  if ! config_file="$(print_git_identity_file)"; then
    # Both places are links, and what goes in the repo is the user's choice.
    NEXT_STEPS+="Your git config is a link, so dotyard didn't write $1 in it. To add it there: git config --global $1 \"$2\""$'\n'
    return 0
  fi
  run_cmd mkdir -p "$(dirname "$config_file")" &&
    run_cmd safe_git -C / config --file "$config_file" "$1" "$2"
}

# Saves the answers. This comes after the tools, because one of them can put a gitconfig in
# place.
apply_git_identity() {
  if [[ -z $PICKED_GIT_NAME$PICKED_GIT_EMAIL ]]; then
    return 0
  fi
  if ! save_git_setting user.name "$PICKED_GIT_NAME" || ! save_git_setting user.email "$PICKED_GIT_EMAIL"; then
    print_always "  git: your name and email weren't saved (see the messages above)"
    SETUP_FAILED=true
  elif [[ $DRY_RUN == true ]]; then
    print_always "  Test: git: your name and email"
  else
    print_always "  git: knows your name and email"
  fi
}

# Says whether the dotfiles repo is one that dotyard init made and that has no commit yet:
# the only file git knows in it is the one that init added.
dotfiles_repo_waits_for_first_commit() {
  ! safe_git -C "$DOTYARD_REPO" rev-parse --quiet --verify HEAD >/dev/null 2>&1 &&
    [[ $(safe_git -C "$DOTYARD_REPO" ls-files 2>/dev/null) == config/.gitkeep ]]
}

# Makes the first commit of a repo that dotyard init made, when that waited for the name and
# email. Also in a later setup, when the first one was stopped. Without a name and email it
# says what to do.
make_waiting_first_commit() {
  if [[ $DRY_RUN == true ]] || ! dotfiles_repo_waits_for_first_commit; then
    return 0
  fi
  if git_knows_setting user.name && git_knows_setting user.email; then
    commit_new_dotfiles_repo "$DOTYARD_REPO"
    return 0
  fi
  NEXT_STEPS+="Tell git who you are: git config --global user.name \"Your Name\", and git config --global user.email you@example.com"$'\n'
  NEXT_STEPS+="Then make the first commit: git -C \"$DOTYARD_REPO\" commit -m \"$FIRST_COMMIT_MESSAGE\""$'\n'
}
