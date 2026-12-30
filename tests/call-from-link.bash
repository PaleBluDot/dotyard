# Lets "dotyard link" call a function that link doesn't call yet, on the fake machine. So
# the tests of a new part can use dotyard's command line, as all others do. When link
# calls the function itself, this changes nothing, and the test can do without it.

# Adds a call to cmd_link, right after the one that installs the extra packages.
# Argument 1: the function. Argument 2: the variable where it puts what failed.
call_from_link() {
  local function_name="$1" failed_variable="$2" code_file
  code_file="$(dirname "$DOTYARD_PROGRAM")/src/commands/link.sh"
  if [[ ! -f $code_file ]]; then
    # The combined file has all the code.
    code_file="$DOTYARD_PROGRAM"
  fi
  if grep -qx "    $function_name" "$code_file"; then
    return 0
  fi
  awk -v function_name="$function_name" -v failed_variable="$failed_variable" '
    { print }
    $0 == "    install_extra_packages" {
      print "    " function_name
      print "    if [[ -n $" failed_variable " ]]; then"
      print "      failed_tools=\"${failed_tools:+$failed_tools, }$" failed_variable "\""
      print "    fi"
      was_added = 1
    }
    END { exit !was_added }' "$code_file" >"$FAKE_MACHINE/changed-code"
  # cat keeps the permissions of the file.
  cat "$FAKE_MACHINE/changed-code" >"$code_file"
}
