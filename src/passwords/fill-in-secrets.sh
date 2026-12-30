# Fills in the references to secrets in a config file.
#
#   {{ secret://vault/item/field }}   from the password manager of this machine
#   {{ op://vault/item/field }}       always from 1Password
#
# A value goes straight from the manager's program into the new file. It is never in a
# message or an argument, and dotyard doesn't look at what is in it: a value with a $, a
# quote, a line break or even another reference stays as it is.

# Says whether a file has secret:// in it.
#   $1: the full path of the file
file_has_secret_references() {
  grep -q 'secret://' "$1" 2>/dev/null
}

# Prints the managers that a file needs, one per line. The manager of this machine can
# be none.
#   $1: the full path of the file
list_managers_for_file() {
  if grep -q 'op://' "$1" 2>/dev/null; then
    echo "1password"
  fi
  if file_has_secret_references "$1"; then
    print_password_manager
  fi
}

# Checks that the managers that a file needs are chosen and installed.
#   $1: the full path of the file with the references
#   $2: what needs it, for the message, such as "ssh: ~/.ssh/config"
# Exit code: 1 when one isn't, after saying so.
check_managers_for_file() {
  local manager
  if file_has_secret_references "$1"; then
    check_password_manager_is_chosen "$2" || return 1
  fi
  # A manager is always one word.
  for manager in $(list_managers_for_file "$1"); do
    check_password_program_is_installed "$manager" "$2" || return 1
  done
}

# Signs in to the managers that a file needs. It is no problem here when that fails:
# filling in the file then fails too, and says why.
#   $1: the full path of the file with the references
sign_in_to_managers_for_file() {
  local manager
  for manager in $(list_managers_for_file "$1"); do
    sign_in_to_password_manager "$manager" || true
  done
}

# Prints how a file is filled in, for messages.
#   $1: the full path of the file with the references
print_way_to_fill_in() {
  if file_has_secret_references "$1"; then
    echo "getting its secrets"
  else
    echo "op inject"
  fi
}

# Writes a copy of a file with the real values in it.
#   $1: the full path of the file with the references
#   $2: the full path of the new file. It is there already, empty, and only the user can
#       read it.
# Exit code: 1 when it failed, with the reason on stderr. The new file is then half done.
fill_in_secrets() {
  if file_has_secret_references "$1"; then
    fill_in_each_reference "$1" "$2"
  else
    # op does the whole file at once. It also knows op:// without {{ }}.
    op inject -f -i "$1" -o "$2" >/dev/null
  fi
}

# Does the work of fill_in_secrets one reference at a time: writes the text before it,
# lets the manager write the value, and goes on with the text after it.
#   $1 and $2: the same as for fill_in_secrets
# Exit code: 1 when it failed, with the reason on stderr.
fill_in_each_reference() {
  local new_file="$2" remaining_text text_before opening manager
  local opening_pattern='[{][{][[:space:]]*(op|secret)://'
  # $(...) drops line breaks at the end. The x keeps them.
  remaining_text="$(cat "$1" && printf x)" || return 1
  remaining_text="${remaining_text%x}"
  while [[ $remaining_text =~ $opening_pattern ]]; do
    opening="${BASH_REMATCH[0]}"
    manager=1password
    if [[ ${BASH_REMATCH[1]} == secret ]]; then
      manager="$(print_password_manager)"
    fi
    text_before="${remaining_text%%"$opening"*}"
    remaining_text="${remaining_text#*"$opening"}"
    printf '%s' "$text_before" >>"$new_file" || return 1
    if [[ $remaining_text != *"}}"* ]]; then
      echo "a reference to a secret has no }} at its end" >&2
      return 1
    fi
    trim_text "${remaining_text%%"}}"*}"
    remaining_text="${remaining_text#*"}}"}"
    write_value_of_reference "$manager" "$TRIMMED_TEXT" "$new_file" || return 1
  done
  printf '%s' "$remaining_text" >>"$new_file"
}

# Adds the value of one reference to the end of the new file.
#   $1: the manager
#   $2: the reference without its start: vault/item/field. All of what comes after the
#       second / is the field: 1Password can have a section there.
#   $3: the full path of the new file
# Exit code: 1 when it failed, with the reason on stderr.
write_value_of_reference() {
  local vault item field
  if [[ $2 != ?*/?*/?* || $2 == *$'\n'* ]]; then
    echo "a reference to a secret isn't in the form vault/item/field" >&2
    return 1
  fi
  vault="${2%%/*}"
  field="${2#*/}"
  item="${field%%/*}"
  field="${field#*/}"
  if ! print_secret "$1" "$vault" "$item" "$field" >>"$3"; then
    echo "couldn't get $2 from $1" >&2
    return 1
  fi
}
