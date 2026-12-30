# Global settings every other file relies on.
#
# Turns on Bash's strict options, and sets the version, where the dotfiles repo
# is looked for, the flags (such as DRY_RUN) and where the log goes. It is
# loaded first, because the other files read these when they load.

# -e: stop at the first command that fails. -u: an unset variable is an error.
# pipefail: a pipeline fails when any part of it fails. errtrace: the trap that
# remembers a failed command also works inside functions.
set -euo pipefail
set -o errtrace

# dotyard's own version. scripts/build --version puts the real one here.
DOTYARD_VERSION="0.0.0-dev"

# ─── The dotfiles repo ──────────────────────────────────────────────────
# Where to look for it, and its URL. DOTYARD_REPO (the folder) and
# DOTYARD_REPO_URL in the environment override them.
readonly SUGGESTED_REPO_DIR="$HOME/Projects/github.com/PaleBluDot/dotfiles"
readonly DEFAULT_REPO_URL="https://github.com/PaleBluDot/dotfiles.git"

# DOTYARD_REPO as it was in the environment, for dotyard info. Later in the run
# it is the folder that was found.
REPO_FROM_ENVIRONMENT="${DOTYARD_REPO:-}"

# dotyard's own repo, which the piped install clones.
readonly SELF_REPO_URL="https://github.com/PaleBluDot/dotyard.git"

# PATH as the user has it. main adds ~/.local/bin to PATH for this run, so the
# check that ~/.local/bin is on PATH has to look at this one.
ORIGINAL_PATH="$PATH"

# false when dotyard is piped into bash. Set by find_dotfiles_repo.
RUNNING_FROM_FILE=false

# ─── Flags ──────────────────────────────────────────────────────────────
# Set from the command line by read_command_line, except QUIET.
DRY_RUN=false         # -d, --dry-run: only show what would happen
FORCE=false           # --force: no questions, no backups
VERBOSE=false         # -v, --verbose: show every step
NO_COLOR_FLAG=false   # --no-color: the banner without colour
REQUIRED_FLAG=false   # --required: link adds the tools to required: in config.yml
HELP_FLAG=false       # -h, --help: explain the command instead of running it
VERSION_FLAG=false    # -V, --version: print the version instead of running it

# true on the interactive screens: info and success messages and the output of
# commands then go to the log only.
QUIET=false

# ─── Logging ────────────────────────────────────────────────────────────
LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotyard"

# Empty until create_log_file has made it, or when that failed.
LOG_FILE=""

# The command that is running, such as link. Every log line has it.
COMMAND_NAME="main"
