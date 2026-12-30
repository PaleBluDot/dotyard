# Reads the lines at the top of a hook that tell dotyard about it, such as
# "# platforms: debian fedora" and "# dry-run: yes". docs/hooks.md explains them.
#
# scripts/check-manifests loads this file too, on its own. So it must not use
# anything from another file in src/.

# What a header line of a hook says. Set by set_hook_header_value.
HOOK_HEADER_VALUE=""

# Finds a header line in a hook: a comment with a name, a colon and a value. It
# has to be one of the first 30 lines. Puts the value in HOOK_HEADER_VALUE,
# without the spaces around it. That is empty when there is no such line.
#   $1: the name before the colon: platforms or dry-run
#   $2: the path of the hook
# Exit code: 1 when the hook doesn't have the line, or can't be read.
set_hook_header_value() {
  local header_name="$1" hook_path="$2" line line_number=0
  # A comment mark (#, //, -- or ;), the name, and the value. In a variable,
  # because Bash versions disagree on quotes after =~.
  local header_pattern='^[[:space:]]*(#|//|--|;)+[[:space:]]*'"$header_name"':(.*)$'
  HOOK_HEADER_VALUE=""
  if [[ ! -r $hook_path ]]; then
    return 1
  fi
  # The || part reads a last line that has no line break after it.
  while [[ $line_number -lt 30 ]] && { IFS= read -r line || [[ -n $line ]]; }; do
    line_number=$((line_number + 1))
    if [[ $line =~ $header_pattern ]]; then
      # Without the \r that Windows editors put at the end of a line. "read"
      # takes off the spaces.
      line="${BASH_REMATCH[2]%$'\r'}"
      read -r HOOK_HEADER_VALUE <<<"$line"
      return 0
    fi
  done <"$hook_path"
  return 1
}
