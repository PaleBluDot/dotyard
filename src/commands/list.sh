# The list command: prints the names of aliases, functions or tools.
#
# Names only, one per line, so the output can be piped into other programs.

# Names only, one per line, so it pipes into fzf or grep: the shared
# aliases, the shared functions, or every tool. Reads the repo; changes
# nothing. Errors go to stderr.

show_list_usage() {
  echo "usage: dotyard list aliases|functions|tools" >&2
}

# Every alias name in config/shell/aliases, sorted, each once. The file is
# read, not sourced, so aliases set only for zsh or only for bash show too.
list_aliases() {
  local file="$DOTYARD_REPO/config/shell/aliases"
  if [[ -z $DOTYARD_REPO || ! -f $file ]]; then
    log error "no aliases file${DOTYARD_REPO:+ at $file}"
    exit 1
  fi
  sed -n 's/^[[:space:]]*alias[[:space:]]\{1,\}\([^=[:space:]]\{1,\}\)=.*/\1/p' "$file" | LC_ALL=C sort -u
}

# Every function: config/shell/functions/ has one file per function, named
# after it.
list_functions() {
  local dir="$DOTYARD_REPO/config/shell/functions" file
  if [[ -z $DOTYARD_REPO || ! -d $dir ]]; then
    log error "no functions folder${DOTYARD_REPO:+ at $dir}"
    exit 1
  fi
  for file in "$dir"/*; do
    if [[ -f $file ]]; then
      printf '%s\n' "${file##*/}"
    fi
  done | LC_ALL=C sort
}

cmd_list() {
  if [[ $# -ne 1 ]]; then
    show_list_usage
    exit 2
  fi
  case "$1" in
    aliases) list_aliases ;;
    functions) list_functions ;;
    tools)
      require_manifest
      list_manifest_tools
      ;;
    *)
      log error "unknown list: $1"
      show_list_usage
      exit 2
      ;;
  esac
}
