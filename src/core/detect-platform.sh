# Works out what kind of machine this is.
#
# detect_platform sets the operating system, the Linux distro, the package manager
# to use, and which platform names in manifest.yml apply here.

DOTYARD_OS=""      # macos | linux | windows
DOTYARD_DISTRO=""  # display only, Linux only: "<NAME> <kernel>"
DISTRO_FAMILY=""        # internal, Linux only: debian | pacman | fedora
PKG_MANAGER=""      # internal: pacman | apt | dnf | brew | winget
PLATFORM=""         # the manifest.yml key: arch | debian | fedora | mac | windows
PLATFORM_KEYS="all" # the keys that apply here, most specific first: "arch linux all"

# Print one field from an os-release file. The file is read, not sourced:
# sourcing would run it as code and overwrite variables like NAME and ID.
read_os_release_field() {
  local field="$1" file="$2"
  local key value
  # "|| [[ -n $key ]]" keeps the last line when the file has no final newline.
  while IFS='=' read -r key value || [[ -n $key ]]; do
    if [[ $key == "$field" ]]; then
      value="${value%\"}"
      value="${value#\"}"
      value="${value%\'}"
      value="${value#\'}"
      printf '%s' "$value"
      return 0
    fi
  done <"$file"
}

# Map "ID ID_LIKE..." to the internal distro ID. The first word that
# matches wins, so ID beats ID_LIKE.
find_distro_family() {
  local word
  # $1 is unquoted on purpose: "omarchy arch" splits into two words.
  for word in $1; do
    case "$word" in
      debian | ubuntu) echo "debian"; return 0 ;;
      arch)            echo "pacman"; return 0 ;;
      fedora)          echo "fedora"; return 0 ;;
    esac
  done
}

detect_linux_distro() {
  local file="/etc/os-release"
  # The os-release spec: use /usr/lib/os-release when /etc has none.
  if [[ ! -r $file ]]; then
    file="/usr/lib/os-release"
  fi
  if [[ ! -r $file ]]; then
    DOTYARD_DISTRO="unknown $(uname -r)"
    log warn "no os-release file found; can't tell which Linux distro this is"
    return 0
  fi

  local id id_like name
  id="$(read_os_release_field ID "$file")"
  id_like="$(read_os_release_field ID_LIKE "$file")"
  name="$(read_os_release_field NAME "$file")"
  log debug "os-release ($file): ID=${id:-<none>} ID_LIKE=${id_like:-<none>} NAME=${name:-<none>}"

  DISTRO_FAMILY="$(find_distro_family "$id $id_like")"
  DOTYARD_DISTRO="${name:-${id:-unknown}} $(uname -r)"

  if [[ -z $DISTRO_FAMILY ]]; then
    log warn "unsupported Linux distro (ID=$id, ID_LIKE=${id_like:-none}); supported: debian, arch and fedora families"
  fi
}

detect_platform() {
  local kernel
  kernel="$(uname -s)"
  log debug "uname -s: $kernel"

  case "$kernel" in
    Darwin)                   DOTYARD_OS="macos" ;;
    Linux)                    DOTYARD_OS="linux"; detect_linux_distro ;;
    MINGW* | MSYS* | CYGWIN*)
      DOTYARD_OS="windows"
      # Git Bash's ln -s silently copies when it can't make a symlink.
      # nativestrict makes it fail instead, so a link is a link or an error.
      export MSYS="winsymlinks:nativestrict${MSYS:+ $MSYS}"
      ;;
    *) log warn "unsupported OS: $kernel" ;;
  esac

  case "$DOTYARD_OS:$DISTRO_FAMILY" in
    linux:pacman) PKG_MANAGER="pacman"; PLATFORM="arch" ;;
    linux:debian) PKG_MANAGER="apt";    PLATFORM="debian" ;;
    linux:fedora) PKG_MANAGER="dnf";    PLATFORM="fedora" ;;
    macos:*)      PKG_MANAGER="brew";   PLATFORM="mac" ;;
    windows:*)    PKG_MANAGER="winget"; PLATFORM="windows" ;;
  esac
  # The manifest.yml keys that apply here, most specific first.
  PLATFORM_KEYS="${PLATFORM:+$PLATFORM }"
  if [[ $DOTYARD_OS == linux ]]; then
    PLATFORM_KEYS+="linux "
  fi
  PLATFORM_KEYS+="all"
  export DOTYARD_PLATFORM="$PLATFORM"

  export DOTYARD_OS DOTYARD_DISTRO
  log debug "DOTYARD_OS=${DOTYARD_OS:-<unknown>} DOTYARD_DISTRO=${DOTYARD_DISTRO:-<none>} package manager=${PKG_MANAGER:-<none>} platform=${PLATFORM:-<none>}"
}
