# Draws the dotyard banner at the start of setup and update.

# Prints how many characters fit on a line of the terminal.
print_terminal_width() {
  if [[ -n ${COLUMNS:-} ]]; then
    echo "$COLUMNS"
  else
    tput cols 2>/dev/null || echo 80
  fi
}

# Prints the word "dotyard" in big letters. figlet made it, with the font
# fraktur. It is kept here because a new machine doesn't have figlet.
print_banner_letters() {
  cat <<'EOF'
   ..                        s                                             ..
 dF                         :8      ..                                   dF
'88bu.             u.      .88     @L                         .u    .   '88bu.
'*88888bu    ...ue888b    :888ooo 9888i   .dL        u      .d88B :@8c  '*88888bu
  ^"*8888N   888R Y888r -*8888888 `Y888k:*888.    us888u.  ="8888f8888r   ^"*8888N
 beWE "888L  888R I888>   8888      888E  888I .@88 "8888"   4888>'88"   beWE "888L
 888E  888E  888R I888>   8888      888E  888I 9888  9888    4888> '     888E  888E
 888E  888E  888R I888>   8888      888E  888I 9888  9888    4888>       888E  888E
 888E  888F u8888cJ888   .8888Lu=   888E  888I 9888  9888   .d888L .+    888E  888F
.888N..888   "*888*P"    ^%888*    x888N><888' 9888  9888   ^"8888*"    .888N..888
 `"888*""      'Y"         'Y"      "88"  888  "888*""888"     "Y"       `"888*""
    ""                                    88F   ^Y"   ^Y'                   ""
                                         98"
                                       ./"
                                      ~`
EOF
}

# Shows the banner. Not when the output goes to a file or another program, or
# when the terminal is too narrow for it.
print_banner() {
  # Red, yellow, green, cyan, blue and magenta. These are the terminal's own
  # colours, so its theme decides how they look.
  local -a colors=(31 33 32 36 34 35)
  local letters line line_number=0 line_count
  if [[ ! -t 1 || $(print_terminal_width) -lt 84 ]]; then
    return 0
  fi
  # $(...) takes off the newline at the end. Put it back, for an empty line below
  # the letters.
  letters="$(print_banner_letters)"$'\n'
  # An empty line first, so that it doesn't touch the line above it.
  printf '\n'
  if [[ $NO_COLOR_FLAG == true ]]; then
    printf '%s\n\n' "$letters"
    return 0
  fi
  # Go through the colours from the top to the bottom line.
  line_count="$(grep -c '' <<<"$letters")"
  while IFS= read -r line; do
    printf '\033[1;%sm%s\033[0m\n' "${colors[line_number * ${#colors[@]} / line_count]}" "$line"
    line_number=$((line_number + 1))
  done <<<"$letters"
  printf '\n'
}
