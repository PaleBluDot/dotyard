# Fills in the colours in theme templates.
#
# One awk program does this for all templates at once. It knows the same
# placeholders as Omarchy, so that a template gives the same file there:
#   {{ name }}  {{ name_strip }} (without #)  {{ name_rgb }} (as 16,16,16)
#   {{ mix first second 35% }}  (also mix_strip and mix_rgb)
#   {{ hypr_gradient name fallback }}  {{ shell_gradient name fallback }}
#   {{ gradient_start name fallback }}
# A placeholder it doesn't know stays as it is.
#
# The program works with every awk: GNU, macOS, mawk and busybox.

# Prints the awk program. Its input is the templates. Its variables:
#   colors_file     the colors.toml of the theme
#   output_folder   where the filled-in files go
#   is_light        1 for a light theme
# Don't indent it: the text has to start at the beginning of the line.
print_theme_awk_program() {
  cat <<'AWK'
# ─── Colours ───

function has_color(name) { return (name in color) && color[name] != "" }

# Gives a colour another colour's value when it has none.
function use_fallback(name, other_name) {
  if (!has_color(name) && has_color(other_name)) color[name] = color[other_name]
}
function trim_spaces(text) {
  sub(/^[ \t]+/, "", text)
  sub(/[ \t]+$/, "", text)
  return text
}
function is_hex_color(value) { return value ~ ("^#" SIX_HEX "$") }

# The number for one hex digit, and for the two digits at a position.
function hex_digit_value(digit) { return index("0123456789abcdef", tolower(digit)) - 1 }
function hex_pair_value(hex, position) {
  return hex_digit_value(substr(hex, position, 1)) * 16 + hex_digit_value(substr(hex, position + 1, 1))
}

# #101010 as 16,16,16.
function hex_to_rgb(value) {
  sub(/^#/, "", value)
  return hex_pair_value(value, 1) "," hex_pair_value(value, 3) "," hex_pair_value(value, 5)
}
function at_most_255(number) { return number > 255 ? 255 : number }

# One of the three parts (red, green, blue) of a mixed colour.
function mix_part(first, second, position, amount) {
  return int(hex_pair_value(first, position) * (1 - amount) + hex_pair_value(second, position) * amount + 0.5)
}

# A colour on the way from the first to the second. The amount says how far:
# 35%, 0.35 and 35 are the same.
function mix_colors(first, second, amount) {
  sub(/^#/, "", first)
  sub(/^#/, "", second)
  if (amount ~ /%$/) {
    sub(/%$/, "", amount)
    amount = amount / 100
  } else {
    amount += 0
    if (amount > 1) amount = amount / 100
  }
  if (amount < 0) amount = 0
  if (amount > 1) amount = 1
  return sprintf("#%02x%02x%02x", mix_part(first, second, 1, amount), mix_part(first, second, 3, amount), mix_part(first, second, 5, amount))
}

# Makes a missing colour by mixing another one with black or white.
function use_mixed_fallback(name, other_name, mix_with, amount) {
  if (!has_color(name) && is_hex_color(color[other_name])) color[name] = mix_colors(color[other_name], mix_with, amount)
}

# ─── Placeholders ───

# The value of a name, or else of the fallback, or else the text itself.
function color_or_fallback(name, fallback) {
  if (has_color(name)) return color[name]
  if (fallback != "" && has_color(fallback)) return color[fallback]
  if (fallback != "") return fallback
  return name
}

# Reads a gradient such as "accent rgba(...) 45deg" into gradient_colors,
# gradient_count and gradient_angle.
function read_gradient(gradient,   word_count, i, words, word) {
  gradient_count = 0
  gradient_angle = ""
  word_count = split(gradient, words)
  for (i = 1; i <= word_count; i++) {
    word = words[i]
    if (word ~ /^-?[0-9]+([.][0-9]+)?deg$/) {
      gradient_angle = word
      sub(/deg$/, "", gradient_angle)
    } else {
      if (has_color(word)) word = color[word]
      gradient_colors[++gradient_count] = word
    }
  }
}

# Any way to write a colour as #rrggbb. Something else stays as it is.
function to_plain_hex(value,   numbers, parts) {
  if (has_color(value)) value = color[value]
  # #rrggbb or #rrggbbaa
  if (value ~ ("^#" SIX_HEX "$") || value ~ ("^#" SIX_HEX TWO_HEX "$")) return substr(value, 1, 7)
  # rgb(rrggbb) or rgba(rrggbbaa)
  if (value ~ ("^[Rr][Gg][Bb][Aa]?[(]" SIX_HEX "(" TWO_HEX ")?[)]$")) {
    numbers = value
    sub(/^[^(]*[(]/, "", numbers)
    return "#" substr(numbers, 1, 6)
  }
  # rgb(1,2,3) or rgba(1,2,3,0.5)
  if (value ~ /^[Rr][Gg][Bb][Aa]?[(][0-9]+,[0-9]+,[0-9]+(,[0-9.]+)?[)]$/) {
    numbers = value
    sub(/^[^(]*[(]/, "", numbers)
    sub(/[)]$/, "", numbers)
    split(numbers, parts, ",")
    return sprintf("#%02x%02x%02x", at_most_255(parts[1] + 0), at_most_255(parts[2] + 0), at_most_255(parts[3] + 0))
  }
  # 0xaarrggbb
  if (value ~ ("^0x" SIX_HEX TWO_HEX "$")) return "#" substr(value, 5, 6)
  return value
}

# A gradient as Hyprland's Lua config wants it.
function hypr_gradient(name, fallback,   gradient, i, result) {
  gradient = color_or_fallback(name, fallback)
  read_gradient(gradient)
  if (gradient_count == 0) return "\"" gradient "\""
  if (gradient_count == 1) return "\"" gradient_colors[1] "\""
  result = "{ colors = {"
  for (i = 1; i <= gradient_count; i++) result = result (i > 1 ? "," : "") " \"" gradient_colors[i] "\""
  result = result " }"
  if (gradient_angle != "") result = result ", angle = " gradient_angle
  return result " }"
}

# A gradient as plain words, for shell scripts.
function shell_gradient(name, fallback,   gradient, i, result) {
  gradient = color_or_fallback(name, fallback)
  read_gradient(gradient)
  if (gradient_count == 0) return gradient
  result = gradient_colors[1]
  for (i = 2; i <= gradient_count; i++) result = result " " gradient_colors[i]
  if (gradient_angle != "") result = result " " gradient_angle "deg"
  return result
}

# The first colour of a gradient, as #rrggbb.
function gradient_start(name, fallback,   gradient) {
  gradient = color_or_fallback(name, fallback)
  read_gradient(gradient)
  return gradient_count == 0 ? to_plain_hex(gradient) : to_plain_hex(gradient_colors[1])
}

# The value for the text inside {{ }}. Sets is_known to 0 when it isn't a
# placeholder.
function placeholder_value(inside,   word_count, words, name, fallback, i, value) {
  is_known = 1
  word_count = split(inside, words)
  if (word_count == 1) {
    if (has_color(words[1])) return color[words[1]]
    name = words[1]
    if (sub(/_strip$/, "", name) && has_color(name)) {
      value = color[name]
      sub(/^#/, "", value)
      return value
    }
    name = words[1]
    if (sub(/_rgb$/, "", name) && is_hex_color(color[name])) return hex_to_rgb(color[name])
  } else if (word_count == 4 && words[1] ~ /^mix(_strip|_rgb)?$/ && is_hex_color(color[words[2]]) && is_hex_color(color[words[3]]) && words[4] ~ /^[0-9]+([.][0-9]+)?%?$/) {
    value = mix_colors(color[words[2]], color[words[3]], words[4])
    if (words[1] == "mix_strip") sub(/^#/, "", value)
    if (words[1] == "mix_rgb") value = hex_to_rgb(value)
    return value
  } else if (word_count >= 2 && words[1] ~ /^(hypr_gradient|shell_gradient|gradient_start)$/) {
    # Everything after the name is the fallback.
    fallback = ""
    for (i = 3; i <= word_count; i++) fallback = fallback (i > 3 ? " " : "") words[i]
    if (words[1] == "hypr_gradient") return hypr_gradient(words[2], fallback)
    if (words[1] == "shell_gradient") return shell_gradient(words[2], fallback)
    return gradient_start(words[2], fallback)
  }
  is_known = 0
  return ""
}

# A line with its placeholders filled in.
function fill_line(line,   filled, start, after_start, end, value) {
  filled = ""
  while ((start = index(line, "{{")) > 0) {
    after_start = substr(line, start + 2)
    end = index(after_start, "}}")
    if (end == 0) break
    value = placeholder_value(substr(after_start, 1, end - 1))
    if (is_known) {
      filled = filled substr(line, 1, start - 1) value
      line = substr(after_start, end + 2)
    } else {
      # Keep the {{ and go on after it.
      filled = filled substr(line, 1, start + 1)
      line = after_start
    }
  }
  return filled line
}

# ─── Reading the theme ───

# Reads the lines name = "value" of colors.toml.
function read_colors_file(   line, equals, name, value) {
  while ((getline line < colors_file) > 0) {
    equals = index(line, "=")
    if (!equals) continue
    name = substr(line, 1, equals - 1)
    value = substr(line, equals + 1)
    gsub(/["' \t]/, "", name)
    if (name == "" || name ~ /^#/) continue
    if (value ~ /["']/) {
      # Only what is between the quotes.
      sub(/^[^"']*["']/, "", value)
      sub(/["'].*$/, "", value)
    } else {
      value = trim_spaces(value)
    }
    if (name !~ /^[A-Za-z0-9_-]+$/ || value !~ /^[A-Za-z0-9#(),._+\/% -]*$/) {
      print "theme-set: colors.toml: skipped " name " (unsupported characters)" > "/dev/stderr"
      continue
    }
    color[name] = value
  }
  close(colors_file)
}

# Gives the colours that the theme doesn't have a value. The order is the same
# as in Omarchy, and it matters: a later line can use an earlier result.
function add_missing_colors(   long_and_short, basic, terminal, i) {
  # Each long name with its short one, which older themes use.
  split("background bg dark_background dark_bg darker_background darker_bg lighter_background lighter_bg foreground fg dark_foreground dark_fg light_foreground light_fg bright_foreground bright_fg", long_and_short)
  for (i = 1; i < 16; i += 2) use_fallback(long_and_short[i], long_and_short[i + 1])

  # The terminal colours color0 to color15.
  use_fallback("background", "color0")
  use_fallback("foreground", "color7")
  if (has_color("background")) color["color0"] = color["background"]
  if (has_color("foreground")) color["color7"] = color["foreground"]
  split("red green yellow blue magenta cyan", basic)
  for (i = 1; i <= 6; i++) {
    use_fallback(basic[i], "color" i)
    use_fallback("bright_" basic[i], "color" (i + 8))
  }
  use_fallback("magenta", "purple")
  use_fallback("bright_magenta", "bright_purple")

  # Shades of the text and the background.
  use_fallback("light_foreground", "color7")
  use_fallback("light_foreground", "foreground")
  use_fallback("bright_foreground", "color15")
  use_fallback("bright_foreground", "foreground")
  if (has_color("bright_foreground")) color["cursor"] = color["bright_foreground"]
  use_fallback("lighter_background", "color0")
  use_fallback("lighter_background", "background")
  use_fallback("dark_foreground", "color8")
  use_fallback("dark_foreground", "foreground")
  use_fallback("muted", "color8")
  use_fallback("muted", "dark_foreground")
  use_fallback("selection", "selection_background")
  use_fallback("selection", "color8")
  use_fallback("selection", "color0")
  use_fallback("selection", "background")
  use_fallback("selection_background", "selection")
  use_fallback("selection_foreground", "bright_foreground")

  # Colours made from others.
  use_fallback("orange", "yellow")
  use_mixed_fallback("brown", "orange", "#000000", "50%")
  use_mixed_fallback("dark_background", "background", "#000000", "25%")
  use_mixed_fallback("darker_background", "background", "#000000", "50%")
  for (i = 1; i <= 6; i++) use_mixed_fallback("bright_" basic[i], basic[i], "#ffffff", "20%")
  use_fallback("purple", "magenta")
  use_fallback("bright_purple", "bright_magenta")

  # The names that older templates use.
  split("background red green yellow blue magenta cyan foreground muted bright_red bright_green bright_yellow bright_blue bright_magenta bright_cyan bright_foreground", terminal)
  for (i = 1; i <= 16; i++) use_fallback("color" (i - 1), terminal[i])
  for (i = 1; i < 16; i += 2) if (has_color(long_and_short[i])) color[long_and_short[i + 1]] = color[long_and_short[i]]
}

# Sets mode and theme_type to light or dark.
function set_light_or_dark(   background) {
  use_fallback("mode", "theme_type")
  if (!has_color("mode")) {
    color["mode"] = "dark"
    background = color["background"]
    if (is_light == 1) color["mode"] = "light"
    # 382 is half of the highest sum of red, green and blue.
    else if (is_hex_color(background) && hex_pair_value(background, 2) + hex_pair_value(background, 4) + hex_pair_value(background, 6) > 382) color["mode"] = "light"
  }
  color["theme_type"] = color["mode"]
}

BEGIN {
  TWO_HEX = "[0-9A-Fa-f][0-9A-Fa-f]"
  SIX_HEX = TWO_HEX TWO_HEX TWO_HEX
  read_colors_file()
  add_missing_colors()
  set_light_or_dark()
}

# The first line of each template: go on with the next output file.
FNR == 1 {
  if (output_file != "") close(output_file)
  file_name = FILENAME
  sub(/.*\//, "", file_name)
  sub(/[.]tpl$/, "", file_name)
  output_file = output_folder "/" file_name
}
{ print fill_line($0) > output_file }
END { if (output_file != "") close(output_file) }
AWK
}
