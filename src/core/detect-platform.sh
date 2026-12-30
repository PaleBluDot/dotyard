# Works out what kind of machine this is.
#
# detect_platform sets the operating system, the Linux distro, the package
# manager to use, and which platform names in a manifest apply here. They are
# empty when dotyard doesn't support the system.

DOTYARD_OS=""       # macos, linux or windows
DOTYARD_DISTRO=""   # Linux only, for messages: the distro's name and the kernel
DISTRO_FAMILY=""    # Linux only: debian, pacman or fedora
PKG_MANAGER=""      # pacman, apt, dnf, brew or winget
PLATFORM=""         # the name in a manifest: arch, debian, fedora, mac or windows

# Every package manager that can install a tool here, in the order they are tried.
# They don't all have to be on this machine.
PLATFORM_PACKAGE_MANAGERS=""

# Every name in a manifest that applies here, the most specific one first:
# "arch linux all".
PLATFORM_KEYS="all"

# Prints the value of one field from an os-release file. The file is read and
# not sourced, because sourcing would run it as code.
#   $1: the field, such as ID
#   $2: the file
read_os_release_field() {
  local wanted_field="$1" os_release_file="$2"
  local field value
  # The || part keeps the last line when the file doesn't end with a newline.
  while IFS='=' read -r field value || [[ -n $field ]]; do
    if [[ $field == "$wanted_field" ]]; then
      # Take off the quotes around the value, double or single.
      value="${value%\"}"
      value="${value#\"}"
      value="${value%\'}"
      value="${value#\'}"
      printf '%s' "$value"
      return 0
    fi
  done <"$os_release_file"
}

# Prints the distro family for the names in an os-release file: debian, pacman
# or fedora. Nothing when none is known.
#   $1: the ID and ID_LIKE fields, with spaces between the names. The first name
#       that is known counts, so ID goes before ID_LIKE.
find_distro_family() {
  local distro_name
  # Not quoted on purpose: "omarchy arch" has to become two words.
  for distro_name in $1; do
    case "$distro_name" in
      debian | ubuntu)
        echo "debian"
        return 0
        ;;
      arch)
        echo "pacman"
        return 0
        ;;
      fedora)
        echo "fedora"
        return 0
        ;;
    esac
  done
}

# Sets DISTRO_FAMILY and DOTYARD_DISTRO from the system's os-release file.
# Warns when the distro isn't supported.
detect_linux_distro() {
  local os_release_file="/etc/os-release"
  # The os-release rules: use /usr/lib/os-release when /etc has none.
  if [[ ! -r $os_release_file ]]; then
    os_release_file="/usr/lib/os-release"
  fi
  if [[ ! -r $os_release_file ]]; then
    DOTYARD_DISTRO="unknown $(uname -r)"
    log warn "no os-release file found; can't tell which Linux distro this is"
    return 0
  fi

  local distro_id similar_distros distro_name
  distro_id="$(read_os_release_field ID "$os_release_file")"
  similar_distros="$(read_os_release_field ID_LIKE "$os_release_file")"
  distro_name="$(read_os_release_field NAME "$os_release_file")"
  log debug "os-release ($os_release_file): ID=${distro_id:-<none>} ID_LIKE=${similar_distros:-<none>} NAME=${distro_name:-<none>}"

  DISTRO_FAMILY="$(find_distro_family "$distro_id $similar_distros")"
  DOTYARD_DISTRO="${distro_name:-${distro_id:-unknown}} $(uname -r)"

  if [[ -z $DISTRO_FAMILY ]]; then
    log warn "unsupported Linux distro (ID=$distro_id, ID_LIKE=${similar_distros:-none}); supported: debian, arch and fedora families"
  fi
}

# Sets DOTYARD_OS, and on Linux also the distro. Warns when the system isn't
# supported.
detect_operating_system() {
  local kernel_name
  kernel_name="$(uname -s)"
  log debug "uname -s: $kernel_name"

  case "$kernel_name" in
    Darwin) DOTYARD_OS="macos" ;;
    Linux)
      DOTYARD_OS="linux"
      detect_linux_distro
      ;;
    MINGW* | MSYS* | CYGWIN*)
      DOTYARD_OS="windows"
      # ln -s in Git Bash makes a copy when it can't make a link, and doesn't
      # say so. nativestrict makes it fail instead.
      export MSYS="winsymlinks:nativestrict${MSYS:+ $MSYS}"
      ;;
    *) log warn "unsupported OS: $kernel_name" ;;
  esac
}

# Sets everything at the top of this file.
detect_platform() {
  detect_operating_system

  case "$DOTYARD_OS:$DISTRO_FAMILY" in
    linux:pacman)
      PKG_MANAGER="pacman"
      PLATFORM="arch"
      PLATFORM_PACKAGE_MANAGERS="pacman yay paru"
      ;;
    linux:debian)
      PKG_MANAGER="apt"
      PLATFORM="debian"
      PLATFORM_PACKAGE_MANAGERS="apt"
      ;;
    linux:fedora)
      PKG_MANAGER="dnf"
      PLATFORM="fedora"
      PLATFORM_PACKAGE_MANAGERS="dnf"
      ;;
    macos:*)
      PKG_MANAGER="brew"
      PLATFORM="mac"
      PLATFORM_PACKAGE_MANAGERS="brew"
      ;;
    windows:*)
      PKG_MANAGER="winget"
      PLATFORM="windows"
      PLATFORM_PACKAGE_MANAGERS="winget choco scoop"
      ;;
  esac

  # These work on every platform, after the ones above.
  PLATFORM_PACKAGE_MANAGERS+=" mise cargo npm"

  PLATFORM_KEYS="${PLATFORM:+$PLATFORM }"
  if [[ $DOTYARD_OS == linux ]]; then
    PLATFORM_KEYS+="linux "
  fi
  PLATFORM_KEYS+="all"

  # Exported for the hooks.
  export DOTYARD_PLATFORM="$PLATFORM"
  export DOTYARD_OS DOTYARD_DISTRO
  log debug "DOTYARD_OS=${DOTYARD_OS:-<unknown>} DOTYARD_DISTRO=${DOTYARD_DISTRO:-<none>} package manager=${PKG_MANAGER:-<none>} platform=${PLATFORM:-<none>}"
}
