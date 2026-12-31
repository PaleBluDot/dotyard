# Fills in the references to secrets in a config file.
#
#   {{ secret://vault/item/field }}   from the password manager of this machine
#   {{ op://vault/item/field }}       always from 1Password, also without {{ }}
#
# read_file_with_references finds the references. The list that the user says yes to
# (link/allow-secrets.sh) and the filled-in file both come from it, so dotyard never
# gets a secret that wasn't in the list.
#
# A value goes straight from the manager's program into the new file. It is never in a
# message or an argument, and dotyard doesn't look at what is in it: a value with a $, a
# quote, a line break or even another reference stays as it is.

# The last file that read_file_with_references read, in pieces and in order. Each piece
# starts with what it is: "text:" or "reference:". A reference is written without
# {{ }}: reference:op://vault/item/field.
FILE_PIECES=()

# true when op may fill in that whole file by itself: it finds the same references then.
OP_CAN_FILL_IN_FILE=false

# What is wrong with a reference in that file, for a message. Never has the reference.
REFERENCE_PROBLEM=""

# The characters that change the direction of text, in UTF-8. A terminal then shows a
# reference in another order than it is. Written as bytes, because Bash 3.2 has no \u.
TEXT_DIRECTION_CHARACTERS=(
  $'\xd8\x9c' $'\xe2\x80\x8e' $'\xe2\x80\x8f'
  $'\xe2\x80\xaa' $'\xe2\x80\xab' $'\xe2\x80\xac' $'\xe2\x80\xad' $'\xe2\x80\xae'
  $'\xe2\x81\xa6' $'\xe2\x81\xa7' $'\xe2\x81\xa8' $'\xe2\x81\xa9'
)

# Checks one reference.
#   $1: the reference without its start: vault/item/field
# Exit code: 1 when dotyard doesn't use it. REFERENCE_PROBLEM then says why.
check_reference() {
  local direction_character
  if [[ $1 == *[[:cntrl:]]* ]]; then
    # The terminal would act on them, and they could hide what is asked for.
    REFERENCE_PROBLEM="a reference to a secret has control characters in it"
    return 1
  fi
  for direction_character in "${TEXT_DIRECTION_CHARACTERS[@]}"; do
    if [[ $1 == *"$direction_character"* ]]; then
      REFERENCE_PROBLEM="a reference to a secret has a character in it that changes the direction of text"
      return 1
    fi
  done
  # The list of used secrets has an arrow between a reference and its file.
  if [[ $1 == *" -> "* ]]; then
    REFERENCE_PROBLEM="a reference to a secret has an arrow (->) in it"
    return 1
  fi
  if [[ $1 != ?*/?*/?* || $1 == */ ]]; then
    REFERENCE_PROBLEM="a reference to a secret isn't in the form vault/item/field"
    return 1
  fi
  # After a ?, 1Password takes another form of the value, such as a private key for
  # OpenSSH. With a $, op puts something else in that place.
  if [[ $1 == *['?$']* ]]; then
    REFERENCE_PROBLEM="a reference to a secret has a ? or a \$ in it, which can't be used in a config file"
    return 1
  fi
  # The field is the last part. private_key is 1Password's own id for it.
  trim_text "${1##*/}"
  case "$TRIMMED_TEXT" in
    [Pp][Rr][Ii][Vv][Aa][Tt][Ee][\ _-][Kk][Ee][Yy])
      REFERENCE_PROBLEM="a reference to a secret asks for a private key, which never goes in a config file"
      return 1
      ;;
  esac
}

# Adds text to FILE_PIECES.
#   $1: the text
add_text_piece() {
  FILE_PIECES+=("text:$1")
  # op could find a reference in this that dotyard doesn't see as one.
  if [[ $1 == *'$'* || $1 == *[Oo][Pp]://* ]]; then
    OP_CAN_FILL_IN_FILE=false
  fi
}

# Adds the pieces of one line to FILE_PIECES.
#   $1: the line
# Exit code: 1 when a reference in it is wrong. REFERENCE_PROBLEM then says why.
add_pieces_of_line() {
  local remaining_text="$1" opening brackets scheme text_before reference
  local opening_pattern='([{][{][[:space:]]*)?([Oo][Pp]|secret)://'
  # What op takes for a reference without {{ }}.
  local bare_reference_pattern='^[A-Za-z0-9._?$/-]*'
  while [[ $remaining_text =~ $opening_pattern ]]; do
    opening="${BASH_REMATCH[0]}"
    brackets="${BASH_REMATCH[1]}"
    scheme="${BASH_REMATCH[2]}"
    text_before="${remaining_text%%"$opening"*}"
    remaining_text="${remaining_text:${#text_before}+${#opening}}"
    if [[ -n $brackets ]]; then
      if [[ $remaining_text != *"}}"* ]]; then
        REFERENCE_PROBLEM="a reference to a secret has no }} at its end"
        return 1
      fi
      trim_text "${remaining_text%%"}}"*}"
      reference="$TRIMMED_TEXT"
      remaining_text="${remaining_text#*"}}"}"
    else
      [[ $remaining_text =~ $bare_reference_pattern ]]
      reference="${BASH_REMATCH[0]}"
      # Only text: secret:// needs {{ }}, op:// alone names nothing, and in
      # "desktop-op://" it is a part of another word.
      if [[ $scheme == secret || $reference != ?*/?*/?* || $text_before == *[A-Za-z0-9+.\\-] ]]; then
        add_text_piece "$text_before$opening"
        continue
      fi
      remaining_text="${remaining_text:${#reference}}"
      # op ends the reference here too when a space or a quote comes next. With another
      # character that isn't sure, so then it can be another reference than this one.
      if [[ -n $remaining_text && $remaining_text != [[:space:]\"\']* ]]; then
        OP_CAN_FILL_IN_FILE=false
      fi
    fi
    check_reference "$reference" || return 1
    add_text_piece "$text_before"
    if [[ $scheme == secret ]]; then
      OP_CAN_FILL_IN_FILE=false
      FILE_PIECES+=("reference:secret://$reference")
    else
      FILE_PIECES+=("reference:op://$reference")
    fi
  done
  add_text_piece "$remaining_text"
}

# Reads a file, and sets FILE_PIECES and OP_CAN_FILL_IN_FILE. It goes through the file
# once, line by line: looking for each reference in all of the text that is left takes
# very long for a large file.
#   $1: the full path of the file
# Exit code: 1 when a reference is wrong or the file can't be read. REFERENCE_PROBLEM
# then says why.
read_file_with_references() {
  local line is_last_line=false
  FILE_PIECES=()
  OP_CAN_FILL_IN_FILE=true
  if [[ ! -r $1 ]]; then
    REFERENCE_PROBLEM="the file with the references can't be read"
    return 1
  fi
  while [[ $is_last_line == false ]]; do
    # read fails on the text after the last line break, but still reads it.
    IFS= read -r line || is_last_line=true
    add_pieces_of_line "$line" || return 1
    if [[ $is_last_line == false ]]; then
      add_text_piece $'\n'
    fi
  done <"$1"
}

# Says whether a file has secret:// in it.
#   $1: the full path of the file
file_has_secret_references() {
  grep -q 'secret://' "$1" 2>/dev/null
}

# Says whether a file can't be filled in because the setting password_manager is none.
#   $1: the full path of the file with the references
file_waits_for_password_manager() {
  file_has_secret_references "$1" && [[ $(print_password_manager) == none ]]
}

# The program that isn't installed, such as op, and its password manager, such as 1password.
# Set by file_waits_for_password_program.
MISSING_PASSWORD_PROGRAM=""
MANAGER_OF_MISSING_PROGRAM=""

# Says whether a file can't be filled in because the program of a password manager isn't
# installed. No when it waits for the setting: then it isn't known yet which program.
#   $1: the full path of the file with the references
# Sets: MISSING_PASSWORD_PROGRAM and MANAGER_OF_MISSING_PROGRAM, when the answer is yes.
file_waits_for_password_program() {
  local manager program_name
  if file_waits_for_password_manager "$1"; then
    return 1
  fi
  # A manager is always one word.
  for manager in $(list_managers_for_file "$1"); do
    program_name="$("print_program_for_$manager")"
    if ! command -v "$program_name" >/dev/null 2>&1; then
      MISSING_PASSWORD_PROGRAM="$program_name"
      MANAGER_OF_MISSING_PROGRAM="$manager"
      return 0
    fi
  done
  return 1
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

# Writes a copy of a file with the real values in it.
#   $1: the full path of the file with the references
#   $2: the full path of the new file. It is there already, empty, and only the user can
#       read it.
# Exit code: 1 when it failed, with the reason on stderr. The new file is then half done.
fill_in_secrets() {
  local piece manager
  if ! read_file_with_references "$1"; then
    echo "$REFERENCE_PROBLEM" >&2
    return 1
  fi
  if [[ $OP_CAN_FILL_IN_FILE == true ]]; then
    # One call for the whole file, which is much quicker.
    run_op inject -f -i "$1" -o "$2" >/dev/null
    return
  fi
  manager="$(print_password_manager)"
  for piece in "${FILE_PIECES[@]}"; do
    case "$piece" in
      text:*) printf '%s' "${piece#text:}" || return 1 ;;
      reference:op://*) print_value_of_reference 1password "${piece#reference:op://}" || return 1 ;;
      reference:secret://*) print_value_of_reference "$manager" "${piece#reference:secret://}" || return 1 ;;
    esac
  done >"$2"
}

# Prints the value of one reference, which check_reference has checked.
#   $1: the manager
#   $2: the reference without its start: vault/item/field. All of what comes after the
#       second / is the field: 1Password can have a section there.
# Exit code: 1 when it failed, with the reason on stderr.
print_value_of_reference() {
  local vault item field
  vault="${2%%/*}"
  field="${2#*/}"
  item="${field%%/*}"
  field="${field#*/}"
  if ! print_secret "$1" "$vault" "$item" "$field"; then
    echo "couldn't get $2 from $1" >&2
    return 1
  fi
}
