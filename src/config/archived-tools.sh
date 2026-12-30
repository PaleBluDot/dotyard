# Knows which tools the user has put away with dotyard archive.
#
# An archived tool has its config in archive/ in the dotfiles repo instead of in
# config/. It isn't a tool for any command until its config is back in config/.

# Says whether a tool is archived. Its config in config/ goes first: after
# "dotyard add" makes a new one, it is a tool again.
#   $1: the tool
tool_is_archived() {
  local archived_path="$DOTYARD_REPO/archive/$1" config_path="$DOTYARD_REPO/config/$1"
  # -e is false for a link to nothing, so that needs -L.
  [[ -e $archived_path || -L $archived_path ]] && [[ ! -e $config_path && ! -L $config_path ]]
}

# Takes the archived tools out of MANIFEST_TOOL_NAMES, the list that every
# command uses. A tool can still be in there because of manifest.yml, a hook or
# dotyard.conf. Those stay as they are, for when the tool comes back.
leave_out_archived_tools() {
  local tool tools_in_use=""
  while IFS= read -r tool; do
    if [[ -n $tool ]] && ! tool_is_archived "$tool"; then
      tools_in_use+="$tool"$'\n'
    fi
  done <<<"$MANIFEST_TOOL_NAMES"
  MANIFEST_TOOL_NAMES="$tools_in_use"
}
