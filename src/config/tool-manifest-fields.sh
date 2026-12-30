# One tool's fields from manifest.yml, for this platform.
#
# Its package, its command, where its links go and what kind of link each one
# is, and the git repos it needs cloned. read-manifest.sh has read them by then.

# Package name on this platform. Empty = nothing to install here (~, no
# package:, or a platform only the hook handles). A list (brew:
# [1password, 1password-cli]) comes out space-separated; package_version,
# pm_install and pm_remove handle each name.
tool_package() {
  _tool_package_get "$1"
  echo "$TOOL_PACKAGE"
}

# tool_package into TOOL_PACKAGE.
TOOL_PACKAGE=""
_tool_package_get() {
  _cfg_load
  _cfg_id "$1"
  TOOL_PACKAGE=""
  if _cfg_pick "CFG_${CFG_ID}_P"; then
    TOOL_PACKAGE="$PICKED"
  fi
}

# Command that proves the tool is installed: command: (this platform's
# entry when it's a map), else the tool's name.
tool_command() {
  _tool_command_get "$1"
  echo "$TOOL_COMMAND"
}

# tool_command into TOOL_COMMAND.
TOOL_COMMAND=""
_tool_command_get() {
  _cfg_load
  _cfg_id "$1"
  TOOL_COMMAND="$1"
  if _cfg_pick "CFG_${CFG_ID}_C" && [[ -n $PICKED ]]; then
    TOOL_COMMAND="$PICKED"
  fi
}

# A dest from manifest.yml as the script uses it: $HOME/… (or ~/…) becomes
# relative to $HOME, anything else absolute stays (a system file). Into DEST.
DEST=""
_dest_norm() {
  DEST="$1"
  case "$DEST" in
    '$HOME/'*) DEST="${DEST#\$HOME/}" ;;
    '${HOME}/'*) DEST="${DEST#\$\{HOME\}/}" ;;
    '~/'*) DEST="${DEST#\~/}" ;;
    "$HOME/"*) DEST="${DEST#"$HOME"/}" ;;
  esac
}

# Links, one "src<TAB>dest" line each: this platform's dest when a link
# has several (no dest for this platform = not linked here). dest is
# relative to $HOME, or absolute for a system file. Nothing for a tool
# that isn't used here.
tool_links() {
  if ! _tool_is_used_here "$1"; then
    return 0
  fi
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_L" src platform dest cur="" best="" best_rank=0
  while IFS="$CFG_SEP" read -r src platform dest; do
    [[ -n $src ]] || continue
    if [[ $src != "$cur" ]]; then
      if [[ -n $cur && -n $best ]]; then
        _dest_norm "$best"
        printf '%s\t%s\n' "$cur" "$DEST"
      fi
      cur="$src" best="" best_rank=0
    fi
    _platform_rank "$platform"
    if [[ $PLATFORM_RANK -gt $best_rank ]]; then
      best="$dest" best_rank=$PLATFORM_RANK
    fi
  done <<<"${!var:-}"
  if [[ -n $cur && -n $best ]]; then
    _dest_norm "$best"
    printf '%s\t%s\n' "$cur" "$DEST"
  fi
}

# What a link is, from its files (nothing to write in manifest.yml), into
# LINK_COPY, LINK_INJECT and LINK_ENABLE (true/false):
#   copy    dest is outside $HOME (/etc, /usr): a root-owned copy, never a
#           symlink (root must not run files you can edit)
#   enable  a copied systemd unit with [Install]: systemctl enable --now
#   inject  a file with op:// references: dest gets a copy filled in from
#           1Password instead of a symlink
# The file checks are kept for the run (CFG_F_<src>), so the lists don't
# grep every file again for every tool.
LINK_COPY=false LINK_INJECT=false LINK_ENABLE=false
_link_flags_get() {
  local src="$1" dest="$2" var src_path
  LINK_COPY=false LINK_INJECT=false LINK_ENABLE=false
  case "$dest" in
    /*) LINK_COPY=true ;;
  esac
  _name_id "$src"
  var="CFG_F_$NAME_ID"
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
  if [[ $LINK_COPY == true ]]; then
    if [[ ${!var} == *u* && $dest == /etc/systemd/* ]]; then
      LINK_ENABLE=true
    fi
  elif [[ ${!var} == *i* ]]; then
    LINK_INJECT=true
  fi
}

# One flag of a link as true/false: _link_flag <src> <dest> copy|inject|enable
_link_flag() {
  _link_flags_get "$1" "$2"
  case "$3" in
    copy) echo "$LINK_COPY" ;;
    inject) echo "$LINK_INJECT" ;;
    enable) echo "$LINK_ENABLE" ;;
  esac
}
tool_link_enable() { _link_flag "$1" "$2" enable; }

# A link dest as a full path, and as shown in messages: under $HOME
# unless it's absolute (system files).
_dest_path() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "$HOME/$1" ;;
  esac
}
_dest_shown() {
  case "$1" in
    /*) echo "$1" ;;
    *) echo "~/$1" ;;
  esac
}

# Repos to clone, one "repo<TAB>dest" line each (dest relative to $HOME).
# owner/repo is on GitHub; anything with :// or git@ is used as written.
tool_clones() {
  if ! _tool_is_used_here "$1"; then
    return 0
  fi
  _cfg_id "$1"
  local var="CFG_${CFG_ID}_K" repo dest
  while IFS="$CFG_SEP" read -r repo dest; do
    if [[ -z $repo && -z $dest ]]; then
      continue
    fi
    case "$repo" in
      *://* | git@*) ;;
      ?*/?*) repo="https://github.com/$repo.git" ;;
    esac
    _dest_norm "$dest"
    printf '%s\t%s\n' "$repo" "$DEST"
  done <<<"${!var:-}"
}
