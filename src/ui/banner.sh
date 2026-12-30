# Draws the dotyard banner at the start of setup and update.

# "dotyard" in figlet's fraktur font, drawn once and kept here so a new
# machine shows it before figlet is installed. It fades through the
# terminal's ANSI colours from top to bottom (red, yellow, green, cyan,
# blue, magenta), so the terminal's theme decides the actual colours. Only
# on a terminal at least 84 columns wide (no banner in pipes, logs or
# narrow windows); --no-color shows it without colour.
print_banner() {
  if [[ ! -t 1 ]]; then
    return 0
  fi
  local cols="${COLUMNS:-}" art
  if [[ -z $cols ]]; then
    cols="$(tput cols 2>/dev/null)" || cols=80
  fi
  if [[ $cols -lt 84 ]]; then
    return 0
  fi
  IFS= read -r -d '' art <<'EOF' || true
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
  # A blank line above, so it doesn't touch the line before it.
  printf '\n'
  if [[ $NO_COLOR_FLAG == true ]]; then
    printf '%s\n\n' "$art"
    return 0
  fi
  # 15 lines over 6 colours: each colour gets its share of the lines.
  local -a colors=(31 33 32 36 34 35)
  local line i=0 total
  total="$(grep -c '' <<<"$art")"
  while IFS= read -r line; do
    printf '\033[1;%sm%s\033[0m\n' "${colors[i * ${#colors[@]} / total]}" "$line"
    i=$((i + 1))
  done <<<"$art"
  printf '\n'
}
