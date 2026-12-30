# Checks what comes from outside before dotyard ssh uses it: names, addresses, users,
# ports and public keys. A wrong one could name another file, or add an option to the
# SSH config or to authorized_keys.

# The kinds of public key that dotyard takes, with a space between.
SSH_KEY_TYPES="ssh-ed25519 sk-ssh-ed25519@openssh.com"
SSH_KEY_TYPES+=" ecdsa-sha2-nistp256 ecdsa-sha2-nistp384 ecdsa-sha2-nistp521"
SSH_KEY_TYPES+=" sk-ecdsa-sha2-nistp256@openssh.com ssh-rsa"

# The name of this computer without its domain, such as laptop. Set by set_computer_name.
COMPUTER_NAME=""

# The two parts of a public key that count, its kind and its text, with a space between.
# Set by set_public_key_parts.
PUBLIC_KEY_TEXT=""

# What comes after them: whose key it is. Can be empty. Set by the same function.
PUBLIC_KEY_NAME=""

# Sets COMPUTER_NAME. It is used in file names, in the SSH config and in the password
# manager.
# Exit code: 1 when the name can't be used, after saying so.
set_computer_name() {
  COMPUTER_NAME="$(uname -n)"
  COMPUTER_NAME="${COMPUTER_NAME%%.*}"
  if [[ $COMPUTER_NAME == localhost || ! $COMPUTER_NAME =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
    log error "this computer needs a name of its own before dotyard can set up SSH, with only letters, numbers, - and _ in it; now it is called \"$COMPUTER_NAME\""
    return 1
  fi
}

# Says whether a text can be the address of a computer: IPv4, IPv6 or a name.
#   $1: the text
is_ssh_address() {
  [[ $1 =~ ^[A-Za-z0-9:][A-Za-z0-9.:-]*$ ]]
}

# Says whether a text can be the name of a user on a computer.
#   $1: the text
is_ssh_user() {
  [[ $1 =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]]
}

# Takes a public key apart, and sets PUBLIC_KEY_TEXT and PUBLIC_KEY_NAME. ssh-keygen
# checks that it is a real key.
#   $1: the line: the kind of key, its text and maybe a name
# Exit code: 1 when it isn't one public key. A line that starts with an option, such as
#   command="...", isn't one either.
set_public_key_parts() {
  local key_type key_text key_name
  PUBLIC_KEY_TEXT=""
  PUBLIC_KEY_NAME=""
  trim_text "$1"
  if [[ $TRIMMED_TEXT == *$'\n'* ]]; then
    return 1
  fi
  read -r key_type key_text key_name <<<"$TRIMMED_TEXT" || return 1
  if ! list_has_word "$SSH_KEY_TYPES" "$key_type" || [[ ! $key_text =~ ^[A-Za-z0-9+/]+=*$ ]] ||
    [[ -z $(print_key_fingerprint - <<<"$key_type $key_text") ]]; then
    return 1
  fi
  PUBLIC_KEY_TEXT="$key_type $key_text"
  set_text_without_control_characters "$key_name"
  PUBLIC_KEY_NAME="$TEXT_WITHOUT_CONTROL_CHARACTERS"
}

# Checks that the program ssh-keygen is there. Every step needs it.
# Exit code: 1 when it isn't, after saying so.
check_ssh_is_installed() {
  if ! command -v ssh-keygen >/dev/null 2>&1 || ! command -v ssh-add >/dev/null 2>&1; then
    log error "SSH isn't installed on this computer; install it first (the package is called openssh, openssh-client or openssh-clients)"
    return 1
  fi
}

# Makes ~/.ssh when it isn't there, so that only the user can read it. Refuses a folder
# that is a part of the dotfiles repo: a private key in it would end up in git.
# Exit code: 1 when the folder can't be used, after saying why.
prepare_ssh_folder() {
  if [[ -n $DOTYARD_REPO ]] && is_inside_dotfiles_repo "$HOME/.ssh"; then
    log error "~/.ssh is a link into your dotfiles repo, so keys could end up in git; make it a real folder first"
    return 1
  fi
  if [[ -d $HOME/.ssh || $DRY_RUN == true ]]; then
    return 0
  fi
  if ! mkdir -m 700 "$HOME/.ssh"; then
    log error "couldn't make the folder ~/.ssh"
    return 1
  fi
}
