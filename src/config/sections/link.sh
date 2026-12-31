# The [[link]] section of a manifest, also for one platform, such as [[link.mac]].

# Checks one line of [[link]]: path in the tool's folder = destination.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_link() {
  find_link_path_mistake
  if [[ -z $LINE_MISTAKE ]]; then
    find_destination_mistake
  fi
}

# Looks for a wrong path in LINE_KEY, on a line of a link section. It can have one
# ../ at the start, for another folder in config/, and no other "." or "..". So it
# never leads out of config/. Sets LINE_MISTAKE when it is wrong.
find_link_path_mistake() {
  case "/${LINE_KEY#../}/" in
    *//* | */./* | */../*)
      LINE_MISTAKE="\"$LINE_KEY\" must be folder, a path in the tool's folder, or ../<folder>/<path>"
      ;;
  esac
}
