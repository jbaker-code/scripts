#!/bin/bash

if [ "${RCLONE_LIB_LOADED}" = "true" ]; then
	echo "Skipping import functions from lib_rclone.sh, they're already sourced in this shell, unset env var RCLONE_LIB_LOADED to reload"
	return 0
fi

################
# RCLONE STUFF #
################

#
# Install rclone on system with 'brew install rclone', then run 'rclone config': https://rclone.org/drive/
#
# Rclone commands (more with `rclone --help`):
#
#    `rclone sync <src> <dst> <flags>` --- syncs src path to dst path recursively: https://rclone.org/commands/rclone_sync/
#
#    `rclone check <src> <dst> <flags>` --- checks src path to dst path recurisvely
#
#    `rclone <cmd> --help` --- see command help ie `rclone sync --help`
#
#    `rclone help flags` --- see global arg flags
#
# Rclone 'sync' args:
#    -d, --dir-slash            # Append a slash to directory names (default true)
#    -c, --checksum             # Check for changes with size & checksum (if available, or fallback to size only)
#    --max-transfer SizeSuffix  # Maximum size of data to transfer (default off)
#    -n, --dry-run              # Do a trial run with no permanent changes
#    -i, --interactive          # Enable interactive mode
#    -v, --verbose count        # Print lots more stuff (repeat for more)
#    -P, --progress             # Show progress during transfer
#    -I, --ignore-times         # Don't skip items that match size and time - transfer all unconditionally
#    --max-connections int      # Maximum number of simultaneous backend API connections, 0 for unlimited
#    --max-duration Duration    # Maximum duration rclone will transfer data for (default 0s)
#    --max-transfer SizeSuffix  # Maximum size of data to transfer (default off)
#    --transfers int            # Number of file transfers to run in parallel (default 4)
#    --bwlimit BwTimetable      # Bandwidth limit in KiB/s, or use suffix B|K|M|G|T|P or a full timetable
#    --bwlimit-file BwTimetable # Bandwidth limit per file in KiB/s, or use suffix B|K|M|G|T|P or a full timetable

export RCLONE_LIB_LOADED="true"
export RCLONE_GDRIVE_PREFIX="gdrive:/rclone"

# arg 1 = source file or folder
# arg 2 = dest path
function my_rclone_push {
	if [ -z "${1}" -o -z "${2}" ]; then
		echo "USAGE: my_rclone_push <src> <dst>"
		echo "  Example: my_rclone_push file.txt blah/ --- syncs file.txt to gdrive:rclone/blah/ folder"
		echo "  Example: my_rclone_push localFolder/ blah/ --- syncs all files recursively from localFolder/ to gdrive:rclone/blah/ folder"
		return
	fi
	rclone sync "${1}" "${RCLONE_GDRIVE_PREFIX}/${2}" --dir-slash --checksum --verbose --progress --transfers 8
}
export my_rclone_push

# arg 1 = source file or folder
# arg 2 = dest path
function my_rclone_push_slow {
	if [ -z "${1}" -o -z "${2}" ]; then
		echo "USAGE: my_rclone_push_slow <src> <dst>"
		echo "  NOTE: transfers slowly (10 mbps)"
		echo "  Example: my_rclone_push_slow file.txt blah/ --- syncs file.txt to gdrive:rclone/blah/ folder"
		echo "  Example: my_rclone_push_slow localFolder/ blah/ --- syncs all files recursively from localFolder/ to gdrive:rclone/blah/ folder"
		return
	fi
	rclone sync "${1}" "${RCLONE_GDRIVE_PREFIX}/${2}" --dir-slash --checksum --verbose --progress --bwlimit 1M --transfers 4
}
export my_rclone_push_slow

# arg 1 = source file or folder
# arg 2 = dest path
function my_rclone_push_test {
	if [ -z "${1}" -o -z "${2}" ]; then
		echo "USAGE: my_rclone_push_test <src> <dst>"
		echo "  Example: my_rclone_push_test file.txt blah/ --- syncs file.txt to gdrive:rclone/blah/ folder"
		echo "  Example: my_rclone_push_test localFolder/ blah/ --- syncs all files recursively from localFolder/ to gdrive:rclone/blah/ folder"
		return
	fi
	rclone sync "${1}" "${RCLONE_GDRIVE_PREFIX}/${2}" --dry-run --dir-slash --checksum --verbose --progress
}
export my_rclone_push_test
