# Stops a test run on a machine where it could touch a real home.
#
# dotyard installs packages and replaces files in the home folder. The tests
# use a fake home, but one mistake in a test would be enough to reach the real
# one. So they only run in two places: the containers from tests/Dockerfile,
# which have the marker file below, and GitHub's own throwaway machines.
# Every test file loads this first, through fake-machine.bash.

# Checks where this runs.
# Arguments: none.
# Prints: the reason and the right command, to stderr, when it refuses.
# Exit code: 0 when it is safe to go on, 1 when it isn't.
check_running_in_container() {
  if [[ -f /etc/dotyard-test-container ]]; then
    return 0
  fi
  # GitHub sets both of these. Many tools set CI alone, so that isn't enough.
  if [[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]; then
    return 0
  fi
  echo "These tests refuse to run here: they could change your real home." >&2
  echo "Run them in containers instead, with: tests/run" >&2
  return 1
}

check_running_in_container || exit 1
