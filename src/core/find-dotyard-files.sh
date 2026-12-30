# Works out how dotyard was installed, and where the files that ship with it are.
#
# dotyard can be a clone of its repo, a release that the curl line from the
# README installed, a package, or a dotyard file on its own. That decides how it
# is updated, and where manifests/ and hooks/ are. Everything here needs
# DOTYARD_FOLDER, which find_dotfiles_repo sets.

# Prints how this dotyard was installed:
#   clone         a clone of dotyard's repo, for working on dotyard
#   release       a release in ~/.local/share/dotyard, from the curl install
#   package       from a package manager, such as apt or Homebrew
#   single-file   a dotyard file on its own, somewhere else
print_installation_kind() {
  if [[ -f $DOTYARD_FOLDER/src/modules.list ]]; then
    echo clone
  elif [[ $DOTYARD_FOLDER == "$(resolve_symlinks "$INSTALL_FOLDER")" ]]; then
    echo release
  elif [[ -d $DOTYARD_FOLDER/../share/dotyard/manifests || $DOTYARD_FOLDER == */scoop/apps/dotyard/* ]]; then
    # Every package puts its data in share/ next to bin/, except Scoop: that
    # keeps everything in one folder.
    echo package
  else
    echo single-file
  fi
}

# Prints how to update this dotyard, for messages: a command, or where to find it.
print_update_command() {
  case "$(print_installation_kind)" in
    clone) echo "git -C $(shorten_home_path "$DOTYARD_FOLDER") pull" ;;
    release) echo "dotyard self-update" ;;
    package) print_package_update_command ;;
    # A release also looks like a file on its own when XDG_DATA_HOME was only set
    # during the install, because dotyard then looks for it in another folder.
    single-file) echo "the installer in the README, https://github.com/$DOTYARD_GITHUB_REPO#install (if XDG_DATA_HOME was set when you installed dotyard, set it to the same folder again and use: dotyard self-update)" ;;
  esac
}

# Prints the command that updates dotyard's package. Homebrew and Scoop are
# known by their folder, because Homebrew can be on a Linux system next to the
# distro's own package manager.
print_package_update_command() {
  case "$DOTYARD_FOLDER" in
    */Cellar/dotyard/*) echo "brew upgrade dotyard" ;;
    */scoop/apps/dotyard/*) echo "scoop update dotyard" ;;
    *)
      case "$PKG_MANAGER" in
        apt) echo "sudo apt install --only-upgrade dotyard" ;;
        dnf) echo "sudo dnf upgrade dotyard" ;;
        # The package is in the AUR, which pacman itself doesn't read.
        pacman) echo "yay -Syu dotyard" ;;
        *) echo "your package manager" ;;
      esac
      ;;
  esac
}

# Prints the folder with the files that ship with dotyard, manifests/ and
# hooks/. In a clone, a release and Scoop they are next to the dotyard file. The
# other packages have them in ../share/dotyard. Prints nothing when they aren't
# there: a dotyard file on its own works without them.
find_shipped_files_folder() {
  if [[ -z $DOTYARD_FOLDER ]]; then
    return 0
  fi
  if [[ -d $DOTYARD_FOLDER/manifests ]]; then
    echo "$DOTYARD_FOLDER"
  elif [[ -d $DOTYARD_FOLDER/../share/dotyard/manifests ]]; then
    # Through cd, so the path has no .. in it.
    (cd "$DOTYARD_FOLDER/../share/dotyard" && pwd -P)
  fi
}

# Prints the same folder, for a command that can't do without the files.
# Exit code: 1, after an error message, when they aren't there.
print_shipped_files_folder() {
  local shipped_files_folder
  shipped_files_folder="$(find_shipped_files_folder)"
  if [[ -z $shipped_files_folder ]]; then
    log error "dotyard's own manifests/ and hooks/ aren't next to ${DOTYARD_FOLDER:-it} or in ../share/dotyard; install dotyard again (see the README)"
    return 1
  fi
  echo "$shipped_files_folder"
}
