#!/bin/sh
#: Name:        BackupFromCron.sh
#: Purpose:     Cron-triggered database backup orchestrator for database nodes.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       BackupFromCron.sh <periodicity> [max_archives]
#:              BackupFromCron.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Backup periodicity tier (e.g. "hourly", "daily", "weekly", "monthly")
#:              $2         [Optional] Maximum number of rotated archives to retain in datastore (defaults to 5)
#:              Environment:
#:              HOME       Root directory of the server deployment toolkit
#:              Dependencies:
#:              - ${HOME}/services/database/Backup.sh
#:              - External binaries: hostname, echo, grep, cut
#:              Exit Codes:
#:              0          Database backup completed cleanly, or skipped on non-database node
#:              1          Missing HOME environment, missing periodicity argument, or backup execution failure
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
############################################################################
set -e
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

fi

backup_script="${HOME}/application/backup/Backup.sh"

set -e

# Restrict execution strictly to database nodes (db-*)
case "$(${HOSTNAME})" in
	db-*)
		;;
	*)
		exit 0
		;;
esac

# Verify that HOME is set in the cron execution environment
if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: HOME environment variable is unset or invalid." >&2
	exit 1
fi

# Validate that the required backup periodicity argument was provided
if [ -z "${1}" ]
then
	"${ECHO}" "Error: Backup periodicity argument is required." >&2
	"${ECHO}" "Usage: $0 <periodicity> [max_archives]" >&2
	exit 1
fi

periodicity="${1}"
max_archives="${2:-5}"

backup_script="${backup_script}"
if [ ! -x "${backup_script}" ]
then
	"${ECHO}" "Error: Database backup script missing or not executable at ${backup_script}" >&2
	exit 1
fi

set +e
"${backup_script}" "${periodicity}" "none" "${max_archives}"
backup_exit_code="$?"
set -e

if [ "${backup_exit_code}" -ne 0 ]
then
	"${ECHO}" "Error: Database Backup.sh failed with exit code ${backup_exit_code}." >&2
	exit 1
fi

exit 0
