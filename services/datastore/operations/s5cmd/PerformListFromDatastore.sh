#!/bin/sh
#: Name:        PerformListFromDatastore.sh
#: Purpose:     Automated S3 datastore object content listing and basename parsing driver using s5cmd.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       PerformListFromDatastore.sh <file_to_list>
#:              PerformListFromDatastore.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Target S3 bucket and object/prefix path to inspect
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - /usr/bin/s5cmd
#:              - /root/.s5cfg-1
#:              - External binaries: cat, echo, grep, cut, date, dirname, mkdir, awk, tr, sed, sleep
#:              Exit Codes:
#:              0          Target datastore path interrogated and matching object basenames printed cleanly
#:              1          Missing /home/homedir.dat, missing arguments, missing s5cmd config, or listing failure
###################################################################################
# License Agreement:
# This file is part of The Wintersys Agile Deployment Toolkit.
# The Agile Deployment Toolkit is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
# The Agile Deployment Toolkit is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# You should have received a copy of the GNU General Public License
# along with The Agile Deployment Toolkit.  If not, see <http://gnu.org>.
####################################################################################
set -e

# Resolve the server toolkit root directory from /home/homedir.dat
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

else
	"${ECHO}" "Error: Application root configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

if [ ! -d "${HOME}/runtime/logs/datastore" ]
then
	"${MKDIR}" -p "${HOME}/runtime/logs/datastore"
fi

LOG_FILE="${HOME}/runtime/logs/datastore/ListFromDatastore.log"

log_error() {
	"${ECHO}" "[$(${DATE} '+%Y-%m-%d %H:%M:%S')] [ERROR] $1" >> "$LOG_FILE" 2>/dev/null || true
}

# Execute a command up to max_attempts times with a short sleep between failures
retry_command()
{
	max_attempts=5
	sleep_interval=3
	attempt=1

	while true
	do
		set +e
		"$@"
		exit_code="$?"
		set -e

		if [ "${exit_code}" -eq 0 ]
		then
			return 0
		fi

		if [ "${attempt}" -ge "${max_attempts}" ]
		then
			log_error "Error: Datastore command failed after ${max_attempts} attempts (exit code ${exit_code})."
			return "${exit_code}"
		fi

		log_error "Warning: Datastore command failed (attempt ${attempt}/${max_attempts}). Retrying in ${sleep_interval}s..."
		attempt="$(${EXPR} "${attempt}" + 1)"
		"${SLEEP}" "${sleep_interval}"
	done
}

status () {
	"${ECHO}" "${1}" | "${TEE}" /dev/fd/3 2>/dev/null
	script_name="$(${ECHO} ${0} | ${AWK} -F'/' '{print $NF}')"
	"${ECHO}" "${script_name}: ${1}" | "${TEE}" -a /dev/fd/4 2>/dev/null
}

if [ -z "$1" ]
then
	status "Error: 1 argument is required."
	status "Usage: $0 <file_to_list>"
	log_error "Script invoked with missing arguments."
	exit 1
fi

file_to_list="$1"

cfg_file="/root/.s5cfg-1"
if [ ! -f "$cfg_file" ]
then
	status "Error: Configuration profile $cfg_file not found."
	log_error "Profile configuration file missing: $cfg_file"
	exit 1
fi

host_base=$("${GREP}" ^host_base "$cfg_file" | "${AWK}" -F'=' '{print $NF}' | "${TR}" -d ' ')

set +e
retry_command "${S5CMD}" --credentials-file "$cfg_file" --endpoint-url "https://${host_base}" ls "s3://${file_to_list}" 2>/dev/null | "${AWK}" '{print $NF}'
s5cmd_status=$?
set -e

if [ $s5cmd_status -ne 0 ]
then
	status "Failed to list file ${file_to_list} from datastore"
	log_error "s5cmd failed to list objects at s3://${file_to_list} (Exit code: $s5cmd_status)"
	exit 1
fi

exit 0
