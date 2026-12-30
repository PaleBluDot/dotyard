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

# Nearly every path starts with the home folder. Without a real one, dotyard would
# write in / or in the current folder.
if [[ ${HOME:-} != /* ]]; then
  echo "[ERROR] HOME has to be the full path of your home folder, and it is \"${HOME:-}\"" >&2
  exit 1
fi

# dotyard's own version. scripts/build --version puts the real one here.
DOTYARD_VERSION="0.0.0-dev"

# ─── The dotfiles repo ──────────────────────────────────────────────────
# The folder used when nothing else names one, and where dotyard init puts a repo.
readonly DEFAULT_REPO_FOLDER="$HOME/dotfiles"

# DOTYARD_REPO as it was in the environment. choose_dotfiles_repo makes it a full
# path. DOTYARD_REPO itself is the folder that was found, later in the run.
REPO_FROM_ENVIRONMENT="${DOTYARD_REPO:-}"

# dotyard's own repo on GitHub, and its releases.
readonly DOTYARD_GITHUB_REPO="PaleBluDot/dotyard"
readonly RELEASES_URL="https://github.com/$DOTYARD_GITHUB_REPO/releases"

# What to do about a tool that dotyard can't install, for messages.
readonly HOOK_HINT="a hook of your own can install it: https://github.com/$DOTYARD_GITHUB_REPO/blob/main/docs/hooks.md"

# The folder that the curl install puts a release in.
readonly INSTALL_FOLDER="${XDG_DATA_HOME:-$HOME/.local/share}/dotyard"

# true while this run has a folder with a download of a new dotyard. When the run
# stops, log_run_end then cleans up. Set by create_download_folder.
DOWNLOAD_FOLDER_IN_USE=false

# true when dotyard init made the folder for the dotfiles repo in this run. When the
# run stops and it is still empty, log_run_end removes it. Set by make_init_folder.
INIT_FOLDER_IS_NEW=false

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
REQUIRED_FLAG=false   # --required: link adds the tools to [[required]] in dotyard.conf
HELP_FLAG=false       # -h, --help: explain the command instead of running it
VERSION_FLAG=false    # -V, --version: print the version instead of running it
PATH_FLAG=""          # --path: the folder for the repo, for init
CHECK_ONLY=false      # --check: self-update only says whether there is a newer dotyard
WANTED_VERSION=""     # --version X.Y.Z after self-update: the version to install

# true on the setup and unlink screens: info and success messages and the output of
# commands then go to the log only.
QUIET=false

# ─── Logging ────────────────────────────────────────────────────────────
LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotyard"

# Empty until create_log_file has made it, or when that failed.
LOG_FILE=""

# true when this system has a journal to write to. Set by find_journal.
JOURNAL_IS_AVAILABLE=false

# The command that is running, such as link. Every log line has it.
COMMAND_NAME="main"
