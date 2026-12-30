# The [[repos]] section of dotyard.conf: the user's own git repos, and where to clone
# them. clone-own-repos.sh clones them.

# Checks one line of [[repos]]: owner/repo or a git address = destination.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_repos() {
  find_own_repo_mistake
  if [[ -z $LINE_MISTAKE ]]; then
    find_destination_mistake
  fi
}

# Looks for a wrong address in LINE_KEY. It becomes an argument of git. Sets LINE_MISTAKE
# when it is wrong.
find_own_repo_mistake() {
  # In variables, because Bash versions disagree on quotes after =~.
  # owner/repo, which is on GitHub.
  local github_name_pattern='^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$'
  local url_pattern='^(https?|ssh|git|file)://[^[:space:]]+$'
  # An SSH address such as git@example.com:owner/repo.git.
  local ssh_address_pattern='^[A-Za-z0-9._][A-Za-z0-9._-]*@[A-Za-z0-9.][A-Za-z0-9.-]*:[^[:space:]]+$'
  # A name and a password, or only a token. SSH needs its name: ssh://git@example.com.
  local login_pattern='^(https?://.*@|[a-z]+://[^/]*:[^/]*@)'
  if [[ $LINE_KEY =~ $login_pattern ]]; then
    LINE_MISTAKE="leave the name and password out of the address: git uses the login you saved"
  elif [[ $LINE_KEY == *::* ]] ||
    [[ ! $LINE_KEY =~ $github_name_pattern && ! $LINE_KEY =~ $url_pattern && ! $LINE_KEY =~ $ssh_address_pattern ]]; then
    LINE_MISTAKE="\"$LINE_KEY\" must be owner/repo or a git address, such as git@example.com:owner/repo.git"
    # A mistyped address can have a password in it, before the @.
    if [[ $LINE_KEY == *@* ]]; then
      LINE_MISTAKE="the address must be owner/repo or a git address, such as git@example.com:owner/repo.git, without a password"
    fi
  fi
}
