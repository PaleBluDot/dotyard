# Global settings every other file relies on.
#
# Turns on Bash's strict options, and sets the version, where the dotfiles repo
# is looked for, the flags (such as DRY_RUN) and where the log goes. It is
# loaded first, because the other files read these when they load.

set -euo pipefail
set -o errtrace

# dotyard's own version. scripts/build --version puts the real one here.
DOTYARD_VERSION="0.0.0-dev"

# ─── The dotfiles repo ──────────────────────────────────────────────────
# Where to look for it, and its URL. DOTYARD_REPO (the folder) and
# DOTYARD_REPO_URL in the environment override them.
readonly SUGGESTED_REPO_DIR="$HOME/Projects/github.com/PaleBluDot/dotfiles"
readonly DEFAULT_REPO_URL="https://github.com/PaleBluDot/dotfiles.git"
# dotyard's own repo, for curl | bash.
readonly SELF_REPO_URL="https://github.com/PaleBluDot/dotyard.git"
ORIGINAL_PATH="$PATH"   # PATH as the user has it (the hint in check_command_folder_on_path checks this)
RUNNING_FROM_FILE=false

# ─── Flags (internal, never exported) ───────────────────────────────────
DRY_RUN=false
FORCE=false
VERBOSE=false
NO_COLOR_FLAG=false   # --no-color: the banner without colour
REQUIRED_FLAG=false   # --required: link adds the tools to required: in config.yml
QUIET=false   # interactive mode: info/success and command output go to the log only
# link/update (#24): a tool's success lines wait in HELD_SUCCESS_MESSAGES while
# HOLDING_SUCCESS_MESSAGES is true. The first other line prints them (something is
# happening); a tool where nothing changed gets one line instead.
HOLDING_SUCCESS_MESSAGES=false
HELD_SUCCESS_MESSAGES=""

# ─── Logging state ──────────────────────────────────────────────────────
LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotyard"
LOG_FILE=""
COMMAND_NAME="main"
