# The doctor command. "doctor" shows what is wrong and changes nothing. "doctor fix"
# repairs what has only one right answer, and says what is left for the user.
#
# A check is a function that finds out what is wrong. It reports each problem with one
# of the two functions below:
#   report_failed_check         the user has to solve it. The message says how.
#   report_repairable_problem   doctor fix repairs it. It names the function that does
#                               that, which is next to the check.
# DOCTOR_CHECKS and DOCTOR_CHECKS_FOR_ONE_TOOL are the lists of checks. The checks are
# in the other doctor- files. doctor-fix.sh goes through the repairs.
#
# doctor keeps its promise to change nothing because no check changes anything. Only
# the functions that a check names as a repair do, and doctor never calls those.

# Every check of "dotyard doctor", in this order. The later ones need what
# check_manifest has read.
readonly DOCTOR_CHECKS=(
  check_config_mistakes
  check_tool_names_in_config
  check_operating_system
  check_git
  check_manifest
  check_unknown_tools_in_config
  check_machine_config
  check_old_theme_setting
  check_own_permissions
  check_dotyard_command_link
  check_git_signing_config
  check_ssh_agent
  check_all_tools
  check_fonts
  check_own_repos
)

# Every check of "dotyard doctor <tool>".
readonly DOCTOR_CHECKS_FOR_ONE_TOOL=(
  check_config_mistakes
  check_operating_system
  check_manifest
  check_tool_exists
  check_git_for_clones
  check_named_tool
)

# The tool on the command line. Empty to check everything.
DOCTOR_TOOL=""

# true for doctor fix. The checks then collect the problems instead of showing them.
DOCTOR_FIXES_PROBLEMS=false

# How many problems the checks have found.
FAILED_CHECKS=0

# true when doctor warned that a tool has a config that isn't linked. That isn't a failed
# check, but doctor doesn't say that all is well then.
CONFIG_IS_NOT_LINKED=false

# The problems that only the user can solve, one per line.
PROBLEMS_FOR_USER=""

# What doctor fix can repair. The three lists have the same order: what the repair does,
# for the user, the function that does it, and its arguments with CONF_SEPARATOR between.
REPAIR_DESCRIPTIONS=()
REPAIR_FUNCTIONS=()
REPAIR_ARGUMENTS=()

# Shows a check that passed.
#   $1: the message
report_passed_check() {
  log unchanged "$1"
}

# Reports a problem that the user has to solve.
#   $1: what is wrong, and what to do about it
report_failed_check() {
  FAILED_CHECKS=$((FAILED_CHECKS + 1))
  # A name with a line break in it could look like another problem in the list.
  set_text_without_control_characters "$1"
  PROBLEMS_FOR_USER+="$TEXT_WITHOUT_CONTROL_CHARACTERS"$'\n'
  if [[ $DOCTOR_FIXES_PROBLEMS != true ]]; then
    log error "$1"
  fi
}

# Reports a problem that doctor fix repairs.
#   $1: what is wrong
#   $2: what the repair does, for the list of doctor fix
#   $3: the function that repairs it
#   $4 to $6: its arguments (optional)
report_repairable_problem() {
  FAILED_CHECKS=$((FAILED_CHECKS + 1))
  set_text_without_control_characters "$2"
  REPAIR_DESCRIPTIONS+=("$TEXT_WITHOUT_CONTROL_CHARACTERS")
  REPAIR_FUNCTIONS+=("$3")
  REPAIR_ARGUMENTS+=("${4:-}$CONF_SEPARATOR${5:-}$CONF_SEPARATOR${6:-}")
  if [[ $DOCTOR_FIXES_PROBLEMS != true ]]; then
    log error "$1 (dotyard doctor fix repairs this)"
  fi
}

# Runs the checks, and starts counting again. doctor fix does this twice.
run_doctor_checks() {
  local check_function
  FAILED_CHECKS=0
  CONFIG_IS_NOT_LINKED=false
  PROBLEMS_FOR_USER=""
  REPAIR_DESCRIPTIONS=()
  REPAIR_FUNCTIONS=()
  REPAIR_ARGUMENTS=()
  if [[ -n $DOCTOR_TOOL ]]; then
    for check_function in "${DOCTOR_CHECKS_FOR_ONE_TOOL[@]}"; do
      "$check_function"
    done
  else
    for check_function in "${DOCTOR_CHECKS[@]}"; do
      "$check_function"
    done
  fi
}

# Prints a number of problems: "1 problem" or "2 problems".
#   $1: the number
print_problem_count() {
  if [[ $1 -eq 1 ]]; then
    echo "1 problem"
  else
    echo "$1 problems"
  fi
}

# Shows how many problems doctor found, and names doctor fix when that helps. Stops the
# run with exit code 1 when there is a problem.
finish_doctor() {
  local tool_name="${DOCTOR_TOOL:+ $DOCTOR_TOOL}" message repairable_count=${#REPAIR_FUNCTIONS[@]}
  if [[ $FAILED_CHECKS -eq 0 && $CONFIG_IS_NOT_LINKED == true ]]; then
    log info "doctor$tool_name: no errors, but a config isn't linked; see the warning above"
    return 0
  elif [[ $FAILED_CHECKS -eq 0 ]]; then
    log unchanged "doctor$tool_name: all checks passed"
    return 0
  fi
  message="doctor$tool_name: $(print_problem_count "$FAILED_CHECKS")"
  if [[ $repairable_count -gt 0 ]]; then
    message+="; to repair $repairable_count of $FAILED_CHECKS, run: dotyard doctor fix$tool_name"
  fi
  log error "$message"
  exit 1
}

# Runs dotyard doctor.
#   $1: fix, to repair what can be repaired (optional)
#   $2: a tool, or nothing to check everything. Without fix, it is $1.
# Exit code: 1 when there is a problem, 2 for wrong arguments.
cmd_doctor() {
  if [[ ${1:-} == fix ]]; then
    DOCTOR_FIXES_PROBLEMS=true
    shift
  fi
  if [[ $# -gt 1 ]]; then
    log error "doctor takes at most one tool (got: $*)"
    exit 2
  fi
  DOCTOR_TOOL="${1:-}"
  # The same as for the setup screen: the settings are read, and nothing is written.
  SETUP_WAITS_FOR_YES=true
  if [[ $DOCTOR_FIXES_PROBLEMS == true ]]; then
    fix_problems
    return 0
  fi
  if [[ $FORCE == true ]]; then
    log warn "--force only does something with: dotyard doctor fix"
  fi
  run_doctor_checks
  if [[ -z $DOCTOR_TOOL ]]; then
    note_hand_installed_packages
    note_ignored_files_without_backup
  fi
  finish_doctor
}
