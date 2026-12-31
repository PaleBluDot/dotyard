# Explains how to get rid of a link to a whole folder that is in the way of a tool's file.
#
# Through that link, the file's place is inside the dotfiles repo, so link stops. dotyard
# doesn't remove such a link itself: another tool can need it. For a link to the tool's own
# folder it does, see replace-folder-links.sh.

# Which folder link is in the way, and what to do. Empty when there is no advice to give.
# Set by set_folder_link_problem.
FOLDER_LINK_PROBLEM=""

# Prints the link outside the dotfiles repo that leads to a place inside it. Nothing when
# there is none, when it leads to the repo itself, or when it is ~/.config: without that,
# every program loses its config.
#   $1: the full path of the place
print_folder_link_into_repo() {
  local folder_link
  folder_link="$(nearest_linked_parent "$1")"
  # A link that is in the repo belongs to the repo. The one that leads there is above it.
  while [[ -n $folder_link ]] && is_inside_dotfiles_repo "$(dirname "$folder_link")"; do
    folder_link="$(nearest_linked_parent "$folder_link")"
  done
  if [[ -n $folder_link && $folder_link != "$HOME/.config" &&
    $(resolve_symlinks "$folder_link") == "$(resolve_symlinks "$DOTYARD_REPO")"/* ]]; then
    echo "$folder_link"
  fi
}

# Sets FOLDER_LINK_PROBLEM for a file of a tool. Changes nothing.
#   $1: the tool
#   $2: the full path of the file's place in the home folder
set_folder_link_problem() {
  local tool="$1" folder_link shown_target other_tool destination links_folder links_file
  local lines_to_change="" tools_to_link="$1"
  FOLDER_LINK_PROBLEM=""
  folder_link="$(print_folder_link_into_repo "$2")"
  # dotyard's own command isn't a tool, so "dotyard link" can't be the advice for it.
  if [[ -z $folder_link ]] || ! is_line_in_list "$tool" "$(list_manifest_tools)"; then
    return 0
  fi
  # link replaces this one itself.
  if folder_is_link_to_tool_config "$tool" "$folder_link" &&
    is_line_in_list "$folder_link" "$(list_tool_links "$tool" | list_folders_with_links)"; then
    return 0
  fi

  while IFS= read -r other_tool; do
    links_folder=false
    links_file=false
    while IFS=$'\t' read -r _ destination; do
      if [[ $HOME/$destination == "$folder_link" ]]; then
        links_folder=true
      elif [[ $HOME/$destination == "$folder_link"/* ]]; then
        links_file=true
      fi
    done < <(list_tool_links "$other_tool")
    if [[ $links_folder == true ]]; then
      lines_to_change+=" $other_tool still links that whole folder: under [[$other_tool.link]] in dotyard.conf, put a line for each file you need in place of the whole folder."
    fi
    # Its files are only there through this link, so it has to be linked again too.
    if [[ $other_tool != "$tool" ]] &&
      { [[ $links_folder == true ]] || { [[ $links_file == true ]] && tool_is_in_config "$other_tool"; }; }; then
      tools_to_link+=" $other_tool"
    fi
  done < <(list_manifest_tools)

  shown_target="$(resolve_symlinks "$folder_link")"
  shown_target="${shown_target#"$(resolve_symlinks "$DOTYARD_REPO")"/}"
  # %q quotes a path with spaces, so that the command can be copied. The ~ has to stay
  # outside the quotes.
  FOLDER_LINK_PROBLEM="$tool: $(shorten_home_path "$folder_link") is still a link to $shown_target in your repo.$lines_to_change Remove that link and link again with: rm ~/$(printf '%q' "${folder_link#"$HOME"/}") && dotyard link $tools_to_link"
}
