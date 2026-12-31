# Installs the fonts in [[fonts]] of dotyard.conf, and removes them again.
#
# A font comes from the system's package manager when that has it, and otherwise from
# the newest release of Nerd Fonts on GitHub. dotyard remembers which fonts it
# installed. It only ever removes those: a font that was there already stays.
#
# The list of fonts that exist is in config/sections/fonts.sh.

# The newest release of Nerd Fonts. Fonts are only ever downloaded from here.
readonly NERD_FONTS_RELEASE_URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download"

# The most that may be in the archive of one font. The biggest one, Iosevka, has 1.2 GB
# in it, and Noto has the most files: 400.
readonly MAX_FONT_BYTES=3000000000
readonly MAX_FONT_FILES=2000

# dotyard remembers a font in the same file as the packages of the tools, with this in
# front of its name. No tool can have a name with a colon in it.
readonly REMEMBERED_FONT_START="font:"

# The fonts that couldn't be installed or removed, with commas between. Set by
# install_fonts and remove_fonts.
FAILED_FONTS=""

# The package of a font on this machine, empty when there is none, and the pattern for
# its files. Set by set_font_fields.
FONT_PACKAGE=""
FONT_FILE_PATTERN=""

# The path of every font file on this machine, one per line. Set by
# load_installed_font_files.
INSTALLED_FONT_FILES=""

# true when dotyard added or removed font files itself, so that programs have to be
# told. A package manager does that for its own fonts.
FONT_FILES_CHANGED=false

# ─── What is there ──────────────────────────────────────────────────────

# Prints the folder with the fonts that dotyard downloaded, one folder for each font.
print_downloaded_fonts_folder() {
  if [[ $DOTYARD_OS == macos ]]; then
    echo "$HOME/Library/Fonts/dotyard"
  else
    echo "${XDG_DATA_HOME:-$HOME/.local/share}/fonts/dotyard"
  fi
}

# Looks up a font in NERD_FONTS.
#   $1: the font
# Sets: FONT_PACKAGE and FONT_FILE_PATTERN.
set_font_fields() {
  local name arch_package homebrew_cask file_pattern
  FONT_PACKAGE=""
  FONT_FILE_PATTERN=""
  while read -r name arch_package homebrew_cask file_pattern; do
    if [[ $name == "$1" ]]; then
      FONT_FILE_PATTERN="$file_pattern"
      case "$PKG_MANAGER" in
        pacman) FONT_PACKAGE="$arch_package" ;;
        brew) FONT_PACKAGE="$homebrew_cask" ;;
      esac
    fi
  done <<<"$NERD_FONTS"
  if [[ $FONT_PACKAGE == - ]]; then
    FONT_PACKAGE=""
  fi
}

# Finds every font file on this machine, also the ones that dotyard didn't install.
# Sets: INSTALLED_FONT_FILES.
load_installed_font_files() {
  if command -v fc-list >/dev/null 2>&1; then
    INSTALLED_FONT_FILES="$(fc-list --format '%{file}\n' 2>/dev/null)" || INSTALLED_FONT_FILES=""
  else
    # macOS has no fc-list. A folder that isn't there is no problem.
    # Hidden folders don't count: a font that wasn't copied completely can be in one.
    INSTALLED_FONT_FILES="$(find "$HOME/Library/Fonts" /Library/Fonts "$HOME/.local/share/fonts" \
      /usr/share/fonts -name '.*' -prune -o -type f -print 2>/dev/null)" || true
  fi
}

# Says whether a font is installed, by dotyard or in any other way. Call
# load_installed_font_files first.
#   $1: the font
font_is_installed() {
  set_font_fields "$1"
  if [[ -d $(print_downloaded_fonts_folder)/$1 ]]; then
    return 0
  fi
  if [[ -n $FONT_PACKAGE ]] && print_one_package_version "$PKG_MANAGER" "$FONT_PACKAGE" >/dev/null; then
    return 0
  fi
  grep -q "/${FONT_FILE_PATTERN}[^/]*$" <<<"$INSTALLED_FONT_FILES"
}

# Prints the fonts that dotyard installed, one per line.
list_remembered_fonts() {
  local remembered_name font_name
  while read -r remembered_name _; do
    font_name="${remembered_name#"$REMEMBERED_FONT_START"}"
    # The name becomes the name of a folder that is deleted, so nothing else than the
    # name of a font may get through, also when somebody changed the file.
    if [[ $font_name != "$remembered_name" && -n $font_name && $font_name != *[!A-Za-z0-9-]* ]]; then
      echo "$font_name"
    fi
  done <<<"$REMEMBERED_PACKAGES"
}

# Forgets the font packages that were removed outside dotyard. When the user installs one
# again, it is the user's, and dotyard leaves it alone.
forget_fonts_that_are_gone() {
  local font_name
  while IFS= read -r font_name; do
    if [[ -n $font_name ]]; then
      forget_packages_that_are_gone "$REMEMBERED_FONT_START$font_name"
    fi
  done <<<"$(list_remembered_fonts)"
}

# Prints the fonts that dotyard installed, on one line with spaces between, for a new
# dotyard.conf. Only names that can be in that file.
join_remembered_fonts() {
  local font_name joined_fonts=""
  while IFS= read -r font_name; do
    # A font in NERD_FONTS always has a pattern.
    set_font_fields "$font_name"
    if [[ -n $FONT_FILE_PATTERN ]] && ! list_has_word "$joined_fonts" "$font_name"; then
      joined_fonts+="${joined_fonts:+ }$font_name"
    fi
  done < <(list_remembered_fonts)
  echo "$joined_fonts"
}

# true once the user said yes to the fonts in setup. That list counts then, whatever
# dotyard.conf had in it before. Set by apply_picked_fonts in ui/setup-fonts.sh.
FONTS_WERE_PICKED=false

# Says whether dotyard.conf says which fonts this machine has: it was there at the start of
# the run, and has a [[fonts]] section, which can be empty. Only then a font that isn't in
# it was taken off by the user. A file that is gone, empty or new says nothing about fonts,
# until the user picks them in setup.
config_lists_fonts() {
  local tool section
  if [[ $FONTS_WERE_PICKED == true ]]; then
    return 0
  fi
  if [[ $CONFIG_IS_NEW == true ]]; then
    return 1
  fi
  while IFS="$CONF_SEPARATOR" read -r _ tool section _; do
    if [[ -z $tool && $section == fonts ]]; then
      return 0
    fi
  done <<<"$MACHINE_CONFIG_LINES"
  return 1
}

# Prints the fonts of this machine's dotyard.conf that aren't installed, one per line.
# Call load_installed_font_files first.
list_missing_fonts() {
  local font_name
  local -a wanted_fonts
  load_machine_config
  read -r -a wanted_fonts <<<"$WANTED_NERD_FONTS"
  for font_name in ${wanted_fonts[@]+"${wanted_fonts[@]}"}; do
    if ! font_is_installed "$font_name"; then
      echo "$font_name"
    fi
  done
}

# Prints the packages of the fonts in dotyard.conf and of the fonts that dotyard installed,
# one per line. Not the downloaded ones.
list_packages_of_fonts() {
  local font_name manager package
  local -a wanted_fonts
  load_machine_config
  read -r -a wanted_fonts <<<"$WANTED_NERD_FONTS"
  for font_name in ${wanted_fonts[@]+"${wanted_fonts[@]}"}; do
    set_font_fields "$font_name"
    if [[ -n $FONT_PACKAGE ]]; then
      echo "$FONT_PACKAGE"
    fi
  done
  # A font that was taken off the list keeps its package until the next link or update.
  while IFS= read -r font_name; do
    while read -r manager package; do
      if [[ -n $package && $manager != release ]]; then
        echo "$package"
      fi
    done <<<"$(list_remembered_packages "$REMEMBERED_FONT_START$font_name")"
  done < <(list_remembered_fonts)
}

# Prints why fonts aren't installed on this machine. Nothing when they are.
print_reason_for_no_fonts() {
  if [[ $DOTYARD_OS == windows ]]; then
    echo "dotyard doesn't install fonts on Windows"
  elif ! has_graphical_interface; then
    echo "this machine has no desktop"
  fi
}

# Adds fonts to FAILED_FONTS.
#   $@: the fonts
add_failed_fonts() {
  local font_name
  for font_name in "$@"; do
    FAILED_FONTS="${FAILED_FONTS:+$FAILED_FONTS, }font $font_name"
  done
}

# Says whether the folder of a downloaded font is in the dotfiles repo, for example
# because the user's fonts folder is a link to it, and git doesn't ignore it there. Such a
# folder is the user's: dotyard writes and deletes nothing in it.
#   $1: the font
font_folder_belongs_to_dotfiles_repo() {
  local font_folder existing_path real_font_folder
  font_folder="$(print_downloaded_fonts_folder)/$1"
  if [[ -z $DOTYARD_REPO ]] || ! is_inside_dotfiles_repo "$font_folder"; then
    return 1
  fi
  # git needs the path without links in it. Only the part that exists can have links.
  existing_path="$(nearest_existing_path "$font_folder")"
  real_font_folder="$(resolve_symlinks "$existing_path")${font_folder#"$existing_path"}"
  ! git_ignores_path "$real_font_folder"
}

# ─── Installing ─────────────────────────────────────────────────────────

# Makes the fonts of this machine the ones in [[fonts]]: installs the missing ones, and
# removes the ones that dotyard installed and that the user took off the list, see
# config_lists_fonts. link, setup and update call this once, after the tools. When one font
# fails, the others are still installed.
# Sets: FAILED_FONTS.
install_fonts() {
  local font_name reason
  local -a fonts_to_remove=() missing_fonts=()
  FAILED_FONTS=""
  # Also when nothing else happens here: a later run can't see that a package was gone.
  forget_fonts_that_are_gone
  load_machine_config
  reason="$(print_reason_for_no_fonts)"
  if [[ -n $reason ]]; then
    if [[ -n $WANTED_NERD_FONTS ]]; then
      log info "fonts: skipped, because $reason"
    fi
    return 0
  fi

  if config_lists_fonts; then
    while IFS= read -r font_name; do
      if [[ -n $font_name ]] && ! list_has_word "$WANTED_NERD_FONTS" "$font_name"; then
        fonts_to_remove+=("$font_name")
      fi
    done <<<"$(list_remembered_fonts)"
  fi
  remove_fonts ${fonts_to_remove[@]+"${fonts_to_remove[@]}"}

  load_installed_font_files
  while IFS= read -r font_name; do
    if [[ -n $font_name ]]; then
      missing_fonts+=("$font_name")
    fi
  done <<<"$(list_missing_fonts)"
  install_missing_fonts ${missing_fonts[@]+"${missing_fonts[@]}"}
}

# Installs fonts that aren't there, each one from a package or from the release of Nerd
# Fonts. Does nothing without a font.
#   $@: the fonts
# Adds the ones that failed to FAILED_FONTS.
install_missing_fonts() {
  local font_name
  local -a fonts_from_packages=() fonts_from_release=()
  for font_name in "$@"; do
    if font_has_package_here "$font_name"; then
      fonts_from_packages+=("$font_name")
    else
      fonts_from_release+=("$font_name")
    fi
  done
  if [[ ${#fonts_from_packages[@]} -gt 0 ]]; then
    install_fonts_from_packages "${fonts_from_packages[@]}"
  fi
  if [[ ${#fonts_from_release[@]} -gt 0 ]]; then
    install_fonts_from_release "${fonts_from_release[@]}"
  fi
  WORK_IN_PROGRESS=""
  tell_programs_about_fonts
}

# Says whether the system's package manager can install a font. pacman can miss it, when
# its lists are old or the machine has other repos.
#   $1: the font
font_has_package_here() {
  set_font_fields "$1"
  if [[ -z $FONT_PACKAGE ]] || ! package_manager_works "$PKG_MANAGER"; then
    return 1
  fi
  [[ $PKG_MANAGER != pacman ]] || pacman_repos_have_package "$FONT_PACKAGE"
}

# Says whether xz has to be installed before a downloaded font can be unpacked. The tar of
# macOS unpacks these files by itself.
xz_is_missing() {
  [[ $DOTYARD_OS != macos ]] && ! command -v xz >/dev/null 2>&1
}

# Prints the name of the package that has xz in it.
print_xz_package() {
  if [[ $PKG_MANAGER == apt ]]; then
    echo xz-utils
  else
    echo xz
  fi
}

# Says whether installing a font needs root: for its package, or for xz, which unpacks a
# downloaded font.
#   $1: the font
font_needs_root() {
  package_manager_uses_root "$PKG_MANAGER" || return 1
  font_has_package_here "$1" || xz_is_missing
}

# Asks for the sudo password when the package manager needs root. Once for all fonts.
#   $1: what it is for, for the message
# Exit code: 1 when sudo isn't there or is refused, after saying so.
get_root_for_fonts() {
  if [[ $DRY_RUN == true || $EUID -eq 0 ]] || ! package_manager_uses_root "$PKG_MANAGER"; then
    return 0
  fi
  if command -v sudo >/dev/null 2>&1 && ask_sudo_password_because "$1 with $PKG_MANAGER"; then
    return 0
  fi
  log error "fonts: $PKG_MANAGER needs root, and sudo isn't installed or was refused"
  return 1
}

# Installs fonts with the system's package manager.
#   $@: the fonts
# Adds the ones that failed to FAILED_FONTS.
install_fonts_from_packages() {
  local font_name has_root=true
  get_root_for_fonts "$*: fonts to install" || has_root=false
  for font_name in "$@"; do
    WORK_IN_PROGRESS="font $font_name"
    if [[ $has_root != true ]] || ! install_font_package "$font_name"; then
      add_failed_fonts "$font_name"
    fi
  done
}

# Installs one font with the system's package manager, and remembers its package.
#   $1: the font
# Exit code: 1 when it failed, after saying so.
install_font_package() {
  local font_name="$1"
  set_font_fields "$font_name"
  log info "font $font_name: installing $FONT_PACKAGE with $PKG_MANAGER"
  # This also remembers the package, but not when it turns out to be there already: then
  # the user has just installed it.
  if ! install_packages "$REMEMBERED_FONT_START$font_name" "$PKG_MANAGER" "$FONT_PACKAGE"; then
    log error "font $font_name: installing $FONT_PACKAGE with $PKG_MANAGER failed; run again with -v to see why"
    return 1
  fi
  if [[ $DRY_RUN == true ]]; then
    return 0
  fi
  report_installed_font "$font_name"
}

# Says that a font was installed.
#   $1: the font
report_installed_font() {
  log success "font $1: installed"
  FINISHED_WORK="${FINISHED_WORK:+$FINISHED_WORK, }font $1"
}

# ─── Downloading ────────────────────────────────────────────────────────

# Installs fonts from the newest release of Nerd Fonts.
#   $@: the fonts
# Adds the ones that failed to FAILED_FONTS.
install_fonts_from_release() {
  local font_name
  local -a fonts_to_download=()
  # Before anything is downloaded or written.
  for font_name in "$@"; do
    if font_folder_belongs_to_dotfiles_repo "$font_name"; then
      log error "font $font_name: not installed, because $(shorten_home_path "$(print_downloaded_fonts_folder)") is in your dotfiles repo; add that folder to .gitignore there first"
      add_failed_fonts "$font_name"
    else
      fonts_to_download+=("$font_name")
    fi
  done
  if [[ ${#fonts_to_download[@]} -eq 0 ]]; then
    return 0
  fi
  if ! require_programs_for_fonts || ! download_fonts "${fonts_to_download[@]}"; then
    add_failed_fonts "${fonts_to_download[@]}"
  fi
}

# Checks that the programs to download and unpack a font are there. xz is installed when
# it is missing: a small Debian doesn't have it, and tar needs it for the release files.
# Exit code: 1 when one isn't there, after saying so.
require_programs_for_fonts() {
  local program xz_package
  for program in curl tar; do
    if ! command -v "$program" >/dev/null 2>&1; then
      log error "fonts: downloading fonts needs $program; install that first"
      return 1
    fi
  done
  if ! xz_is_missing; then
    return 0
  fi
  xz_package="$(print_xz_package)"
  WORK_IN_PROGRESS="$xz_package"
  log info "fonts: unpacking fonts needs xz; installing $xz_package"
  get_root_for_fonts "$xz_package: needed to unpack fonts, to install" || return 1
  if ! run_package_manager install "$PKG_MANAGER" "$xz_package"; then
    log error "fonts: installing $xz_package with $PKG_MANAGER failed; run again with -v to see why"
    return 1
  fi
}

# Downloads fonts, checks them and puts each one in its own folder.
#   $@: the fonts
# Adds the ones that failed to FAILED_FONTS.
# Exit code: 1 when no font could be tried, after saying so. FAILED_FONTS is unchanged then.
download_fonts() {
  local font_name download_folder
  if [[ $DRY_RUN == true ]]; then
    SOMETHING_CHANGED=true
    for font_name in "$@"; do
      log info "dry run, would download $NERD_FONTS_RELEASE_URL/$font_name.tar.xz into $(shorten_home_path "$(print_downloaded_fonts_folder)/$font_name"), after checking its SHA-256"
    done
    return 0
  fi
  # A new folder each time, that only the user can open. After Ctrl-C it stays behind in
  # the system's folder for temporary files.
  if ! download_folder="$(mktemp -d)"; then
    log error "fonts: couldn't make a folder to download them to"
    return 1
  fi
  # The checksums of all fonts, once. Without them no font can be installed, so a machine
  # without a network waits for this one download and not for one of each font.
  if ! download_from_nerd_fonts SHA-256.txt "$download_folder"; then
    rm -rf "$download_folder"
    return 1
  fi
  for font_name in "$@"; do
    WORK_IN_PROGRESS="font $font_name"
    log info "font $font_name: downloading it from the newest release of Nerd Fonts"
    if download_and_place_font "$font_name" "$download_folder"; then
      report_installed_font "$font_name"
    else
      add_failed_fonts "$font_name"
    fi
    # Fonts are big, so each one is gone before the next one comes.
    rm -rf "$download_folder/$font_name.tar.xz" "$download_folder/unpacked"
  done
  rm -rf "$download_folder"
}

# Downloads one font, checks it and puts it in its own folder.
#   $1: the font
#   $2: a folder with SHA-256.txt of the release in it, for the download
# Exit code: 1 when a step failed, after saying so. Nothing is installed then.
download_and_place_font() {
  local font_name="$1" download_folder="$2"
  local archive="$2/$1.tar.xz" unpacked_folder="$2/unpacked"
  download_from_nerd_fonts "$font_name.tar.xz" "$download_folder" || return 1
  check_font_checksum "$font_name" "$download_folder" || return 1
  check_font_archive "$font_name" "$archive" || return 1
  # -o: the files belong to the user, also when that is root.
  if ! mkdir "$unpacked_folder" || ! tar -xJof "$archive" -C "$unpacked_folder"; then
    log error "font $font_name: unpacking $font_name.tar.xz failed"
    return 1
  fi
  place_font_files "$font_name" "$unpacked_folder"
}

# Downloads one file of the newest release of Nerd Fonts, only over https, also when
# GitHub sends curl on to another address.
#   $1: the name of the file
#   $2: the folder to put it in
# Exit code: 1 when it failed, after saying so.
download_from_nerd_fonts() {
  # No limit on the whole download, because a connection can be slow. It only stops when
  # there is no connection in 20 seconds, or no data for 30.
  if ! run_cmd curl -fsSL --proto '=https' --proto-redir '=https' \
    --connect-timeout 20 --speed-limit 1 --speed-time 30 \
    -o "$2/$1" "$NERD_FONTS_RELEASE_URL/$1"; then
    log error "fonts: downloading $NERD_FONTS_RELEASE_URL/$1 failed"
    return 1
  fi
}

# Checks a downloaded font against SHA-256.txt of the release, which lists a checksum and
# a file name on each line.
#   $1: the font
#   $2: the folder with both files
# Exit code: 1 when the checksum is wrong or missing, after saying so.
check_font_checksum() {
  local font_name="$1" download_folder="$2" expected_checksum actual_checksum
  expected_checksum="$(awk -v file_name="$font_name.tar.xz" '$2 == file_name { print $1 }' "$download_folder/SHA-256.txt")"
  actual_checksum="$(calculate_sha256 <"$download_folder/$font_name.tar.xz")"
  if [[ -z $expected_checksum || $expected_checksum != "$actual_checksum" ]]; then
    log error "font $font_name: $font_name.tar.xz has the wrong SHA-256 checksum (expected ${expected_checksum:-one in SHA-256.txt}, got $actual_checksum); not installing it"
    return 1
  fi
  log debug "font $font_name: SHA-256 matches ($actual_checksum)"
}

# Checks what is in a downloaded font before it is unpacked: only files and folders, none
# with a path that leads out of the folder it is unpacked in, and not far too much.
#   $1: the font
#   $2: the archive
# Exit code: 1 when there is something else in it, after saying so.
check_font_archive() {
  local font_name="$1" archive="$2" paths details
  if ! paths="$(tar -tJf "$archive" 2>/dev/null)" || ! details="$(tar --numeric-owner -tvJf "$archive" 2>/dev/null)"; then
    log error "font $font_name: $font_name.tar.xz can't be read; not installing it"
    return 1
  fi
  # Each line of the details starts with the kind: - is a file and d a folder.
  if grep -qE '^[^-d]| link to ' <<<"$details" || grep -qE '^/|(^|/)\.\.(/|$)' <<<"$paths"; then
    log error "font $font_name: $font_name.tar.xz has links in it, or files that belong in another folder; not installing it"
    return 1
  fi
  # The size is the third word on Linux (0/0 is one word), and the fifth on macOS.
  if ! awk -v max_bytes="$MAX_FONT_BYTES" -v max_files="$MAX_FONT_FILES" '
    { total_bytes += ($2 ~ /\//) ? $3 : $5 }
    END { exit (total_bytes > max_bytes || NR > max_files) }' <<<"$details"; then
    log error "font $font_name: $font_name.tar.xz has far more in it than a font; not installing it"
    return 1
  fi
}

# Copies the font and license files of an unpacked font to one folder.
#   $1: the folder where the font was unpacked
#   $2: the folder to copy them to
# Exit code: 1 when one couldn't be copied. "find -exec cp" would hide that.
copy_font_files() {
  local font_files font_file
  font_files="$(find "$1" -type f \( -name '*.ttf' -o -name '*.otf' -o -iname '*licen[cs]e*' -o -name 'OFL*' \))" || return 1
  while IFS= read -r font_file; do
    cp "$font_file" "$2/" || return 1
  done <<<"$font_files"
}

# Copies the font and license files of an unpacked font to their own folder, and
# remembers the font.
#   $1: the font
#   $2: the folder where it was unpacked
# Exit code: 1 when it failed, after saying so. There is no half-installed font then.
place_font_files() {
  local font_name="$1" unpacked_folder="$2" fonts_folder final_folder new_folder
  fonts_folder="$(print_downloaded_fonts_folder)"
  final_folder="$fonts_folder/$font_name"
  if [[ -z $(find "$unpacked_folder" -type f \( -name '*.ttf' -o -name '*.otf' \)) ]]; then
    log error "font $font_name: there is no font in $font_name.tar.xz; not installing it"
    return 1
  fi
  if [[ -e $final_folder || -L $final_folder ]]; then
    log error "font $font_name: $(shorten_home_path "$final_folder") is in the way; left it alone"
    return 1
  fi
  # In a hidden folder first, which programs skip. Then one move puts it in place. After
  # Ctrl-C, the hidden folder of an earlier run can still be there.
  rm -rf "$fonts_folder/.$font_name".??????
  if ! mkdir -p "$fonts_folder" || ! new_folder="$(mktemp -d "$fonts_folder/.$font_name.XXXXXX")"; then
    log error "font $font_name: can't write in $(shorten_home_path "$fonts_folder")"
    return 1
  fi
  # Remembered before the move. When the run stops in between, the font can still be
  # removed later, and the next run installs it again.
  if ! copy_font_files "$unpacked_folder" "$new_folder" ||
    ! chmod 644 "$new_folder"/* || ! chmod 755 "$new_folder" ||
    ! remember_package "$REMEMBERED_FONT_START$font_name" release "$font_name" ||
    ! mv "$new_folder" "$final_folder"; then
    rm -rf "$new_folder"
    log error "font $font_name: couldn't copy it to $(shorten_home_path "$final_folder")"
    return 1
  fi
  FONT_FILES_CHANGED=true
}

# Makes programs see the fonts that were added or removed. macOS does it by itself.
tell_programs_about_fonts() {
  if [[ $FONT_FILES_CHANGED != true ]] || ! command -v fc-cache >/dev/null 2>&1; then
    return 0
  fi
  FONT_FILES_CHANGED=false
  if ! run_cmd fc-cache; then
    log warn "fonts: fc-cache failed, so programs may not see the change before you log in again"
  fi
}

# ─── Removing ───────────────────────────────────────────────────────────

# Removes fonts that dotyard installed. Does nothing without a font.
#   $@: the fonts, from list_remembered_fonts
# Adds the ones that failed to FAILED_FONTS.
remove_fonts() {
  local font_name manager package has_root=true
  if [[ $# -eq 0 ]]; then
    return 0
  fi
  for font_name in "$@"; do
    while read -r manager package; do
      WORK_IN_PROGRESS="font $font_name"
      if [[ $manager == release ]]; then
        remove_downloaded_font "$font_name" || add_failed_fonts "$font_name"
      elif [[ -n $package ]]; then
        remove_font_package "$font_name" "$manager" "$package" || add_failed_fonts "$font_name"
      fi
    done <<<"$(list_remembered_packages "$REMEMBERED_FONT_START$font_name")"
  done
  WORK_IN_PROGRESS=""
  tell_programs_about_fonts
}

# Removes a font that dotyard downloaded.
#   $1: the font
# Exit code: 1 when it failed, after saying so.
remove_downloaded_font() {
  local font_name="$1" fonts_folder font_folder
  fonts_folder="$(print_downloaded_fonts_folder)"
  font_folder="$fonts_folder/$font_name"
  if [[ -d $font_folder ]]; then
    if font_folder_belongs_to_dotfiles_repo "$font_name"; then
      log error "font $font_name: $(shorten_home_path "$font_folder") is in your dotfiles repo, so it isn't removed; delete it there yourself"
      return 1
    fi
    if ! run_cmd rm -rf "$font_folder"; then
      log error "font $font_name: couldn't remove $(shorten_home_path "$font_folder")"
      return 1
    fi
    if [[ $DRY_RUN == true ]]; then
      return 0
    fi
    FONT_FILES_CHANGED=true
    log success "font $font_name: removed"
    # Only when it is empty now.
    rmdir "$fonts_folder" 2>/dev/null || true
  fi
  forget_package "$REMEMBERED_FONT_START$font_name" release "$font_name"
}

# Removes the package of a font. It stays when the user has it in [[packages]] too, and
# when the package manager refuses, because something else needs it. dotyard then forgets
# it: the name is off the list already, so every later run would fail in the same way.
#   $1: the font
#   $2: the package manager
#   $3: the package
# Exit code: 1 without root, after saying so.
remove_font_package() {
  local font_name="$1" manager="$2" package="$3"
  if package_is_in_extra_packages "$manager" "$package"; then
    log info "font $font_name: kept the package $package, because it is in [[packages]] in dotyard.conf"
  elif package_manager_has_package "$manager" "$package"; then
    get_root_for_fonts "$font_name: a font to remove" || return 1
    if ! run_package_manager remove "$manager" "$package"; then
      log warn "font $font_name: $manager couldn't remove the package $package, so it stays; something else can need it"
    elif [[ $DRY_RUN != true ]]; then
      log success "font $font_name: removed $package"
    fi
  fi
  if [[ $DRY_RUN != true ]]; then
    forget_package "$REMEMBERED_FONT_START$font_name" "$manager" "$package"
  fi
}
