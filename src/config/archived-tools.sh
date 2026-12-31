# Knows which tools the user has put away with dotyard archive.
#
# An archived tool has its config in archive/ in the dotfiles repo instead of in
# config/. It isn't a tool for any command until its config is back in config/.
# Only unlink and wipe still take it, to remove what was left behind on this machine.

# Says whether a tool is archived. Its config in config/ goes first: after
# "dotyard add" makes a new one, it is a tool again. A name that can't be a tool
# never is: it becomes a part of paths, and .. would lead out of archive/.
#   $1: the tool
tool_is_archived() {
  local archived_path="$DOTYARD_REPO/archive/$1" config_path="$DOTYARD_REPO/config/$1"
  # -e is false for a link to nothing, so that needs -L.
  tool_name_is_valid "$1" && [[ -e $archived_path || -L $archived_path ]] && [[ ! -e $config_path && ! -L $config_path ]]
}

# Says whether a tool isn't a tool any more, but can have left something on this machine: it
# is archived, or dotyard still remembers a package that it installed for it.
#   $1: the tool
tool_is_left_behind() {
  tool_is_archived "$1" ||
    { tool_name_is_valid "$1" && ! tool_exists "$1" && [[ -n $(list_remembered_packages "$1") ]]; }
}

# Prints all of those tools, one per line and each one once.
list_left_behind_tools() {
  local archived_path tool listed_tools=""
  while IFS= read -r tool; do
    if [[ -n $tool ]] && tool_is_left_behind "$tool" && ! is_line_in_list "$tool" "$listed_tools"; then
      listed_tools+="$tool"$'\n'
      echo "$tool"
    fi
  done < <(
    for archived_path in "$DOTYARD_REPO/archive"/*; do
      echo "${archived_path##*/}"
    done
    list_remembered_tools
  )
}

# Takes the archived tools out of MANIFEST_TOOL_NAMES, the list that every
# command uses. A tool can still be in there because of a hook or dotyard.conf.
# Those stay as they are, for when the tool comes back.
leave_out_archived_tools() {
  local tool tools_in_use=""
  while IFS= read -r tool; do
    if [[ -n $tool ]] && ! tool_is_archived "$tool"; then
      tools_in_use+="$tool"$'\n'
    fi
  done <<<"$MANIFEST_TOOL_NAMES"
  MANIFEST_TOOL_NAMES="$tools_in_use"
}
