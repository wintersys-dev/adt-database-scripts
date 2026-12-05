#!/bin/sh
#: Name:        PerformDeleteFromDatastore.sh
#: Purpose:     Automated S3 datastore object purging and recursive tree deletion driver using s3cmd.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       PerformDeleteFromDatastore.sh <file_to_delete> <count>
#:              PerformDeleteFromDatastore.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Target S3 bucket and object key path (trailing "root" enables --recursive deletion)
#:              $2         [Required] Integer configuration ID selecting /root/.s3cfg-<count>
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - /usr/bin/s3cmd
#:              - /root/.s3cfg-<count>
#:              - External binaries: cat, echo, grep, cut, date, dirname, mkdir, awk, tr, sleep
#:              Exit Codes:
#:              0          Target object purged cleanly from the datastore namespace
#:              1          Missing /home/homedir.dat, missing arguments, missing s3cmd config, or deletion failure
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

if [ ! -d ${HOME}/runtime/logs/datastore ]
then
	"${MKDIR}" -p ${HOME}/runtime/logs/datastore
fi

LOG_FILE="${HOME}/runtime/logs/datastore/DeleteFromDatastore.log"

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

if [ -z "$1" ] || [ -z "$2" ]
then
	"${ECHO}" "Error: 2 arguments are required."
	"${ECHO}" "Usage: $0 <file_to_delete> <count>"
	log_error "Script invoked with missing arguments."
	exit 1
fi

file_to_delete="$1"
count="$2"

cfg_file="/root/.s3cfg-${count}"
if [ ! -f "$cfg_file" ]
then
	"${ECHO}" "Error: Configuration profile $cfg_file not found."
	log_error "Profile configuration file missing: $cfg_file"
	exit 1
fi

host_base=$("${GREP}" ^host_base "$cfg_file" | "${AWK}" -F'=' '{print $NF}' | "${TR}" -d ' ')

recursive=""
if [ "${file_to_delete%root}" != "$file_to_delete" ]
then
	file_to_delete="${file_to_delete%root}"
	recursive="--recursive"
fi

set +e
if [ -n "$recursive" ]
then
	retry_command "${S3CMD}" --recursive --force --config="$cfg_file" --host="https://${host_base}" del "s3://${file_to_delete}" >/dev/null 2>&1
else
	retry_command "${S3CMD}" --force --config="$cfg_file" --host="https://${host_base}" del "s3://${file_to_delete}" >/dev/null 2>&1
fi
s3cmd_status=$?
set -e

if [ $s3cmd_status -ne 0 ]
then
	"${ECHO}" "Failed to delete file ${file_to_delete} from datastore"
	log_error "s3cmd failed to delete s3://${file_to_delete} (Recursive: ${recursive:-no}, Exit code: $s3cmd_status)"
	exit 1
fi

exit 0
