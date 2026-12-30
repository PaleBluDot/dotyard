# The [[settings]] section of dotyard.conf.
#
# To add a setting:
#
#   1. Add a line to CONF_SETTINGS, and a function check_setting_<name> below. dotyard
#      config, the completions and the messages use the same list.
#   2. Describe it in the help of config, in src/commands/help-texts.sh, in the text
#      for a new dotyard.conf, in src/config/write-machine-config.sh, and in
#      docs/manifest.md.
#   3. Add a test with a wrong value to tests/command-line/read-conf-file.bats.
#
# print_setting, in machine-config.sh, gives the value to the code that uses it.

# Every key that [[settings]] can have, in the order that dotyard config prints them.
CONF_SETTINGS="repo"
CONF_SETTINGS+=" shell"
CONF_SETTINGS+=" log_file"
CONF_SETTINGS+=" backup_suffix"
CONF_SETTINGS+=" check_for_updates"
CONF_SETTINGS+=" password_manager"
CONF_SETTINGS+=" keep_password_session"
CONF_SETTINGS+=" ssh_key_vault"
CONF_SETTINGS+=" ssh_server_vault"

# Every login shell that dotyard can set.
CONF_SHELLS="zsh bash fish"

# Every password manager that dotyard knows, with a space between. How to add one is in
# src/passwords/password-manager.sh.
PASSWORD_MANAGERS="1password"

# Checks one line of [[settings]], with the function for its key.
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_settings() {
  if [[ $LINE_KEY == theme ]]; then
    # From an older dotyard, which did themes. It is no mistake, so that the file still
    # works, but nothing uses it. doctor says that the line can go.
    return 0
  fi
  # Only a name from the list becomes the name of a function.
  if list_has_word "$CONF_SETTINGS" "$LINE_KEY"; then
    run_line_check "check_setting_$LINE_KEY" "$1"
  else
    set_unknown_key_mistake "$1" "$CONF_SETTINGS"
  fi
}

# ─── One check for each setting ──────────────────────────────────────────

# Each function checks the value of one setting, in LINE_VALUE, and sets LINE_MISTAKE
# when it is wrong.

# repo: any text is fine here. Whether the folder is a dotfiles repo can change while the
# file stays the same, so that is checked when the repo is used.
check_setting_repo() {
  return 0
}

# shell: one of the login shells that dotyard can set.
check_setting_shell() {
  if ! list_has_word "$CONF_SHELLS" "$LINE_VALUE"; then
    LINE_MISTAKE="shell must be one of: $CONF_SHELLS"
  fi
}

# log_file: the full path of a file. The file doesn't have to exist.
check_setting_log_file() {
  expand_home_folder "$LINE_VALUE"
  if [[ $FULL_PATH != /* || $FULL_PATH == */ || -d $FULL_PATH ]]; then
    LINE_MISTAKE="log_file must be the full path of a file, such as ~/dotyard.log"
  fi
}

# backup_suffix: it is added to file names, so a / would name another folder.
check_setting_backup_suffix() {
  if [[ $LINE_VALUE == *[!A-Za-z0-9._-]* ]]; then
    LINE_MISTAKE="backup_suffix can have only letters, numbers, ., _ and -, such as .bak"
  fi
}

# check_for_updates: true or false.
check_setting_check_for_updates() {
  if [[ $LINE_VALUE != true && $LINE_VALUE != false ]]; then
    LINE_MISTAKE="check_for_updates must be true or false"
  fi
}

# password_manager: none, or one of the managers that dotyard knows.
check_setting_password_manager() {
  if ! list_has_word "none $PASSWORD_MANAGERS" "$LINE_VALUE"; then
    LINE_MISTAKE="password_manager must be one of: none $PASSWORD_MANAGERS"
  fi
}

# keep_password_session: true or false.
check_setting_keep_password_session() {
  if [[ $LINE_VALUE != true && $LINE_VALUE != false ]]; then
    LINE_MISTAKE="keep_password_session must be true or false"
  fi
}

# ssh_key_vault: where dotyard ssh finds and makes SSH keys in the password manager.
check_setting_ssh_key_vault() {
  check_vault_name
}

# ssh_server_vault: where dotyard ssh register puts how to reach a computer.
check_setting_ssh_server_vault() {
  check_vault_name
}

# Checks the name of a vault, in LINE_VALUE. It becomes a part of a reference such as
# secret://vault/item/field, and an argument of the manager's program.
# Sets: LINE_MISTAKE when it is wrong.
check_vault_name() {
  if [[ $LINE_VALUE == -* || $LINE_VALUE == *[!A-Za-z0-9\ ._-]* ]]; then
    LINE_MISTAKE="$LINE_KEY can have only letters, numbers, spaces, ., _ and -, and can't start with a -; for a vault with another name, use its id"
  fi
}
