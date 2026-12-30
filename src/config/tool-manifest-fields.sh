# One tool's fields from manifest.yml, for this platform.
#
# Its package, its command, where its links go and what kind of link each one
# is, and the git repos it needs cloned. read-manifest.sh has read them by then.

# Package name on this platform. Empty = nothing to install here (~, no
# package:, or a platform only the hook handles). A list (brew:
# [1password, 1password-cli]) comes out space-separated; print_package_version,
# install_packages and remove_packages handle each name.
print_tool_package() {
  set_tool_package "$1"
  echo "$TOOL_PACKAGE"
}

# print_tool_package into TOOL_PACKAGE.
TOOL_PACKAGE=""
set_tool_package() {
  load_manifest
  set_tool_variable_prefix "$1"
  TOOL_PACKAGE=""
  if set_platform_value "${TOOL_VARIABLE_PREFIX}_PACKAGE"; then
    TOOL_PACKAGE="$PLATFORM_VALUE"
  fi
}

# Command that proves the tool is installed: command: (this platform's
# entry when it's a map), else the tool's name.
print_tool_command() {
  set_tool_command "$1"
  echo "$TOOL_COMMAND"
}

# print_tool_command into TOOL_COMMAND.
TOOL_COMMAND=""
set_tool_command() {
  load_manifest
  set_tool_variable_prefix "$1"
  TOOL_COMMAND="$1"
  if set_platform_value "${TOOL_VARIABLE_PREFIX}_COMMAND" && [[ -n $PLATFORM_VALUE ]]; then
    TOOL_COMMAND="$PLATFORM_VALUE"
  fi
}

# A dest from manifest.yml as the script uses it: $HOME/… (or ~/…) becomes
# relative to $HOME, anything else absolute stays (a system file). Into NORMALIZED_DESTINATION.
NORMALIZED_DESTINATION=""
set_normalized_destination() {
  NORMALIZED_DESTINATION="$1"
  case "$NORMALIZED_DESTINATION" in
    '$HOME/'*) NORMALIZED_DESTINATION="${NORMALIZED_DESTINATION#\$HOME/}" ;;
    '${HOME}/'*) NORMALIZED_DESTINATION="${NORMALIZED_DESTINATION#\$\{HOME\}/}" ;;
    '~/'*) NORMALIZED_DESTINATION="${NORMALIZED_DESTINATION#\~/}" ;;
    "$HOME/"*) NORMALIZED_DESTINATION="${NORMALIZED_DESTINATION#"$HOME"/}" ;;
  esac
}

# Links, one "src<TAB>dest" line each: this platform's dest when a link
# has several (no dest for this platform = not linked here). dest is
# relative to $HOME, or absolute for a system file. Nothing for a tool
# that isn't used here.
list_tool_links() {
  if ! tool_is_used_here "$1"; then
    return 0
  fi
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_LINKS" src platform dest cur="" best="" best_rank=0
  while IFS="$FIELD_SEPARATOR" read -r src platform dest; do
    [[ -n $src ]] || continue
    if [[ $src != "$cur" ]]; then
      if [[ -n $cur && -n $best ]]; then
        set_normalized_destination "$best"
        printf '%s\t%s\n' "$cur" "$NORMALIZED_DESTINATION"
      fi
      cur="$src" best="" best_rank=0
    fi
    set_platform_rank "$platform"
    if [[ $PLATFORM_RANK -gt $best_rank ]]; then
      best="$dest" best_rank=$PLATFORM_RANK
    fi
  done <<<"${!var:-}"
  if [[ -n $cur && -n $best ]]; then
    set_normalized_destination "$best"
    printf '%s\t%s\n' "$cur" "$NORMALIZED_DESTINATION"
  fi
}

# What a link is, from its files (nothing to write in manifest.yml), into
# LINK_IS_COPY, LINK_HAS_SECRETS and LINK_IS_SYSTEMD_UNIT (true/false):
#   copy    dest is outside $HOME (/etc, /usr): a root-owned copy, never a
#           symlink (root must not run files you can edit)
#   enable  a copied systemd unit with [Install]: systemctl enable --now
#   inject  a file with op:// references: dest gets a copy filled in from
#           1Password instead of a symlink
# The file checks are kept for the run (LINK_SOURCE_CONTENT_<src>), so the lists don't
# grep every file again for every tool.
LINK_IS_COPY=false LINK_HAS_SECRETS=false LINK_IS_SYSTEMD_UNIT=false
set_link_kind() {
  local src="$1" dest="$2" var src_path
  LINK_IS_COPY=false LINK_HAS_SECRETS=false LINK_IS_SYSTEMD_UNIT=false
  case "$dest" in
    /*) LINK_IS_COPY=true ;;
  esac
  set_variable_name_part "$src"
  var="LINK_SOURCE_CONTENT_$VARIABLE_NAME_PART"
  if [[ -z ${!var:-} ]]; then
    src_path="$DOTYARD_REPO/config/$src"
    printf -v "$var" '%s' "-"
    if [[ -f $src_path ]]; then
      if grep -q 'op://' "$src_path" 2>/dev/null; then
        printf -v "$var" '%s' "${!var}i"
      fi
      if grep -q '^\[Install\]' "$src_path" 2>/dev/null; then
        printf -v "$var" '%s' "${!var}u"
      fi
    fi
  fi
  if [[ $LINK_IS_COPY == true ]]; then
    if [[ ${!var} == *u* && $dest == /etc/systemd/* ]]; then
      LINK_IS_SYSTEMD_UNIT=true
    fi
  elif [[ ${!var} == *i* ]]; then
    LINK_HAS_SECRETS=true
  fi
}

# One flag of a link as true/false: _link_flag <src> <dest> copy|inject|enable
_link_flag() {
  set_link_kind "$1" "$2"
  case "$3" in
    copy) echo "$LINK_IS_COPY" ;;
    inject) echo "$LINK_HAS_SECRETS" ;;
    enable) echo "$LINK_IS_SYSTEMD_UNIT" ;;
  esac
}
tool_link_enable() { _link_flag "$1" "$2" enable; }

# A link dest as a full path, and as shown in messages: under $HOME
# unless it's absolute (system files).
full_destination_path() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "$HOME/$1" ;;
  esac
}
shown_destination_path() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "~/$1" ;;
  esac
}

# Repos to clone, one "repo<TAB>dest" line each (dest relative to $HOME).
# owner/repo is on GitHub; anything with :// or git@ is used as written.
list_tool_clones() {
  if ! tool_is_used_here "$1"; then
    return 0
  fi
  set_tool_variable_prefix "$1"
  local var="${TOOL_VARIABLE_PREFIX}_CLONES" repo dest
  while IFS="$FIELD_SEPARATOR" read -r repo dest; do
    if [[ -z $repo && -z $dest ]]; then
      continue
    fi
    case "$repo" in
      *://* | git@*) ;;
      ?*/?*) repo="https://github.com/$repo.git" ;;
    esac
    set_normalized_destination "$dest"
    printf '%s\t%s\n' "$repo" "$NORMALIZED_DESTINATION"
  done <<<"${!var:-}"
}
