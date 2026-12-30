# The list command: prints the names of aliases, functions or tools.
#
# Only names, one per line, so that other programs such as fzf and grep can read
# them. Errors go to stderr.

# Shows how to use dotyard list.
show_list_usage() {
  echo "usage: dotyard list aliases|functions|tools" >&2
}

# Prints the names in config/shell/aliases, sorted, each one once. The file is
# read and not run, so that aliases for only zsh or only Bash are there too.
# Stops the run with exit code 1 when the file isn't there.
list_aliases() {
  local aliases_file="$DOTYARD_REPO/config/shell/aliases" alias_names alias_name
  require_dotfiles_repo
  if [[ ! -f $aliases_file ]]; then
    log error "no aliases file at $aliases_file"
    exit 1
  fi
  # Keeps "name" from lines such as: alias name='command'
  alias_names="$(sed -n 's/^[[:space:]]*alias[[:space:]]\{1,\}\([^=[:space:]]\{1,\}\)=.*/\1/p' "$aliases_file" | LC_ALL=C sort -u)"
  if [[ -n $alias_names ]]; then
    while IFS= read -r alias_name; do
      set_text_without_control_characters "$alias_name"
      printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS"
    done <<<"$alias_names"
  fi
}

# Prints the names of the shell functions, sorted. config/shell/functions has
# one file for each function, with the same name.
# Stops the run with exit code 1 when the folder isn't there.
list_functions() {
  local functions_folder="$DOTYARD_REPO/config/shell/functions" function_file
  require_dotfiles_repo
  if [[ ! -d $functions_folder ]]; then
    log error "no functions folder at $functions_folder"
    exit 1
  fi
  for function_file in "$functions_folder"/*; do
    if [[ -f $function_file ]]; then
      set_text_without_control_characters "${function_file##*/}"
      printf '%s\n' "$TEXT_WITHOUT_CONTROL_CHARACTERS"
    fi
  done | LC_ALL=C sort
}

# Runs dotyard list.
#   $1: aliases, functions or tools
# Exit code: 1 when there is nothing to read, 2 for wrong arguments.
cmd_list() {
  if [[ $# -ne 1 ]]; then
    show_list_usage
    exit 2
  fi
  case "$1" in
    aliases) list_aliases ;;
    functions) list_functions ;;
    tools)
      # Only the names: Tab runs this, so it has to be quick.
      require_dotfiles_repo
      load_tool_names
      printf '%s' "$MANIFEST_TOOL_NAMES"
      ;;
    *)
      log error "unknown list: $1"
      show_list_usage
      exit 2
      ;;
  esac
}
