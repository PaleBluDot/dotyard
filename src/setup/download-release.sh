# Gets releases of dotyard from GitHub.
#
# curl does it. While the repo is private, GitHub answers curl with a 404, and
# then the gh command does it when it is installed and logged in.

# A version the way releases have it: three numbers. It is in a variable because
# Bash versions disagree on quotes after =~.
readonly RELEASE_VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'

# The newest release, such as 1.2.3. Set by set_latest_version.
LATEST_VERSION=""

# Says whether the gh command can be used: it is installed and logged in.
gh_is_logged_in() {
  command -v gh >/dev/null 2>&1 && gh auth token >/dev/null 2>&1
}

# Explains a 404 when gh can't help.
#   $1: what wasn't found
explain_not_found() {
  log error "GitHub has no $1 for you (404): either it doesn't exist, or dotyard's repo is private and you need the GitHub CLI, logged in with: gh auth login"
}

# Asks GitHub for the newest release and sets LATEST_VERSION. Changes nothing on
# this machine.
# Exit code: 1, after an error message, when that failed.
set_latest_version() {
  local answer http_status page_url tag=""
  LATEST_VERSION=""
  if ! command -v curl >/dev/null 2>&1; then
    log error "finding the latest dotyard needs curl; install that first"
    return 1
  fi
  # "latest" leads to the page of the newest release: .../releases/tag/v1.2.3.
  # curl prints the status and the address where it ended up.
  if ! answer="$(curl -sSL --max-time 20 -o /dev/null -w '%{http_code} %{url_effective}' "$RELEASES_URL/latest")"; then
    log error "couldn't reach GitHub to find the latest dotyard"
    return 1
  fi
  http_status="${answer%% *}"
  page_url="${answer#* }"

  case "$http_status" in
    200) tag="${page_url##*/}" ;;
    404)
      if ! gh_is_logged_in; then
        explain_not_found "dotyard release"
        return 1
      fi
      if ! tag="$(gh release view --repo "$DOTYARD_GITHUB_REPO" --json tagName --jq .tagName </dev/null)"; then
        log error "gh couldn't find the latest dotyard release"
        return 1
      fi
      ;;
    *)
      log error "GitHub answered with status $http_status when asked for the latest dotyard"
      return 1
      ;;
  esac

  # Without any release, GitHub shows the list of releases instead. And a network with a
  # login page, such as in a hotel, answers with that page.
  if [[ ! ${tag#v} =~ $RELEASE_VERSION_PATTERN ]]; then
    log error "couldn't find a dotyard release: there is none yet, or your network wants you to log in on a web page first"
    return 1
  fi
  LATEST_VERSION="${tag#v}"
}

# Downloads one file of a release.
#   $1: the version
#   $2: the name of the file
#   $3: the folder to put it in
# Exit code: 1, after an error message, when that failed.
download_release_file() {
  local version="$1" file_name="$2" download_folder="$3" http_status
  # No limit on the whole download, because a connection can be slow. It only
  # stops when there is no connection in 20 seconds, or no data for 30.
  if ! http_status="$(curl -sSL --connect-timeout 20 --speed-limit 1 --speed-time 30 -o "$download_folder/$file_name" -w '%{http_code}' "$RELEASES_URL/download/v$version/$file_name")"; then
    log error "downloading $file_name of dotyard $version failed"
    return 1
  fi
  case "$http_status" in
    200) return 0 ;;
    404) ;;
    *)
      log error "downloading $file_name of dotyard $version failed: GitHub answered with status $http_status"
      return 1
      ;;
  esac

  if ! gh_is_logged_in; then
    explain_not_found "$file_name of dotyard $version"
    return 1
  fi
  log debug "GitHub answered curl with a 404; downloading $file_name with gh"
  # --clobber: replace what curl saved, which is GitHub's "not found" page.
  if ! gh release download "v$version" --repo "$DOTYARD_GITHUB_REPO" --pattern "$file_name" \
    --dir "$download_folder" --clobber </dev/null; then
    log error "gh couldn't download $file_name of dotyard $version"
    return 1
  fi
}

# Checks the downloaded archive against SHA256SUMS, which lists a checksum and a
# file name on each line.
#   $1: the folder with both files
# Exit code: 1, after an error message, when the checksum is wrong or missing.
check_release_checksum() {
  local download_folder="$1" expected_checksum actual_checksum
  expected_checksum="$(awk '$2 == "dotyard.tar.gz" { print $1 }' "$download_folder/SHA256SUMS")"
  actual_checksum="$(calculate_sha256 <"$download_folder/dotyard.tar.gz")"
  if [[ -z $expected_checksum || $expected_checksum != "$actual_checksum" ]]; then
    log error "dotyard.tar.gz has the wrong SHA-256 checksum (expected ${expected_checksum:-one in SHA256SUMS}, got $actual_checksum); not installing it"
    return 1
  fi
  log debug "dotyard.tar.gz: SHA-256 matches ($actual_checksum)"
}

# Downloads a release, checks it and unpacks it, into <folder>/dotyard-<version>.
#   $1: the version
#   $2: an empty folder
# Exit code: 1, after an error message, when any step failed.
download_and_unpack_release() {
  local version="$1" download_folder="$2"
  local new_program="$download_folder/dotyard-$version/dotyard"
  download_release_file "$version" SHA256SUMS "$download_folder" || return 1
  download_release_file "$version" dotyard.tar.gz "$download_folder" || return 1
  check_release_checksum "$download_folder" || return 1
  if ! tar -xzf "$download_folder/dotyard.tar.gz" -C "$download_folder"; then
    log error "unpacking dotyard.tar.gz failed"
    return 1
  fi
  # The last check before it replaces a dotyard that works.
  if [[ ! -f $new_program ]] || ! bash -n "$new_program"; then
    log error "dotyard.tar.gz doesn't have a working dotyard $version in it"
    return 1
  fi
}
