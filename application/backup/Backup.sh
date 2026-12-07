#!/bin/sh
#: Name:        Backup.sh
#: Purpose:     Exports the application database, uploads it to the distributed datastore, rotates old archives, and verifies integrity.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       Backup.sh "<periodicity>" ["build-machine"|"none"] [max_archives]
#:              Backup.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Backup periodicity (hourly, daily, weekly, monthly, bimonthly, shutdown, manual)
#:              $2         [Optional] Pass "build-machine", "none", or omit
#:              $3         [Optional] Number of rotated archives to retain (defaults to MAXARCHIVES config or 5)
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/processing/GetIP.sh
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/services/datastore/config/wrapper/ListFromDatastore.sh
#:              - ${HOME}/services/datastore/operations/MountDatastore.sh
#:              - ${HOME}/services/datastore/operations/ListFromDatastore.sh
#:              - ${HOME}/services/datastore/operations/GetFromDatastore.sh
#:              - ${HOME}/services/datastore/operations/PutToDatastore.sh
#:              - ${HOME}/services/datastore/operations/MoveDatastoreObject.sh
#:              - ${HOME}/services/datastore/operations/DeleteFromDatastore.sh
#:              - ${HOME}/services/database/BackupDatabase.sh
#:              - ${HOME}/services/email/SendEmail.sh
#:              - External binaries: cat, echo, grep, cut, sed, awk, tr, date, mkdir, rm, mv, cmp, sort, systemd-inhibit
#:              Exit Codes:
#:              0          Database backup completed and verified (or skipped safely due to uninstalled state)
#:              1          Missing arguments, invalid periodicity/retention count, or inconsistent/failed backup verification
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

# Resolve the toolkit root directory from the server tracking file
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

	export HOME
else
	echo "Application root configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

list_from_datastore_script="${HOME}/services/datastore/config/wrapper/ListFromDatastore.sh"
get_ip_script="${HOME}/utilities/processing/GetIP.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
backup_database_script="${HOME}/services/database/BackupDatabase.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"

# Validate required periodicity argument before redirecting output
if [ -z "${1}" ]
then
	"${ECHO}" "Error: This script requires the <Build periodicity> parameter to be set." >&2
	"${ECHO}" "Usage: $0 <hourly|daily|weekly|monthly|bimonthly|shutdown|manual> [build-machine|none] [max_archives]" >&2
	exit 1
fi

# Abort silently if the deployment has not completed initial installation
if [ -z "$("${list_from_datastore_script}" "config" "INSTALLED_SUCCESSFULLY")" ]
then
	exit 0
fi

machine_ip="$("${get_ip_script}")"

# Initialize backup log directory and redirect stdout/stderr to timestamped log files
log_dir="${HOME}/logs/backup"
if [ ! -d "${log_dir}" ]
then
	"${MKDIR}" -p "${log_dir}"
fi

timestamp="$(${DATE} +%Y%m%d%H%M%S)"
log_file="backup_out_${timestamp}"
err_file="backup_err_${timestamp}"

"${ECHO}" "Log file is at: ${log_dir}/${log_file} on machine with IP address ${machine_ip}"
"${ECHO}" "Error file is at: ${log_dir}/${err_file} on machine with IP address ${machine_ip}"

exec 1>>"${log_dir}/${log_file}"
exec 2>>"${log_dir}/${err_file}"

# Extract deployment and database configuration values
DB_PORT="$("${extract_config_value_script}" 'DBPORT')"
WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
BUILD_ARCHIVE_CHOICE="$("${extract_config_value_script}" 'BUILDARCHIVCECHOICE')"
CLOUDHOST="$("${extract_config_value_script}" 'CLOUDHOST')"
MULTI_REGION="$("${extract_config_value_script}" 'MULTIREGION')"
PRIMARY_REGION="$("${extract_config_value_script}" 'PRIMARYREGION')"

WEBSITE_NAME="$(${ECHO} "${WEBSITE_URL}" | ${AWK} -F'.' '{print $2}')"

provider_id=""
if [ "${MULTI_REGION}" = "1" ] && [ "${PRIMARY_REGION}" = "0" ]
then
	provider_id="-${CLOUDHOST}"
fi

# Normalize and validate backup periodicity and optional parameters
period="$(${ECHO} "${1}" | ${TR} '[:upper:]' '[:lower:]')"
build_machine=""
max_archives=""

case "${2}" in
	build-machine)
		build_machine="build-machine"
		max_archives="${3}"
		;;
	none|'')
		build_machine=""
		max_archives="${3}"
		;;
	*[!0-9]*)
		"${ECHO}" "Error: Invalid second parameter (${2}). Expected 'build-machine', 'none', or numeric max_archives." >&2
		exit 1
		;;
	*)
		build_machine=""
		max_archives="${2}"
		;;
esac

if [ -z "${max_archives}" ]
then
	max_archives="$("${extract_config_value_script}" 'MAXARCHIVES' 2>/dev/null || true)"
fi
if [ -z "${max_archives}" ]
then
	max_archives="5"
fi

case "${max_archives}" in
	''|*[!0-9]*)
		"${ECHO}" "Error: max_archives (${max_archives}) must be a non-negative integer." >&2
		exit 1
		;;
esac

case "${period}" in
	hourly|daily|weekly|monthly|bimonthly|shutdown|manual)
		;;
	*)
		"${ECHO}" "Error: Invalid periodicity (${period}) passed to backup script." >&2
		exit 1
		;;
esac

bucket_suffix="${period}${provider_id}"
datastore_ops="${HOME}/services/datastore/operations"

mount_datastore_script="${datastore_ops}/MountDatastore.sh"
list_from_datastore_script_2="${datastore_ops}/ListFromDatastore.sh"
move_datastore_object_script="${datastore_ops}/MoveDatastoreObject.sh"
put_to_datastore_script="${datastore_ops}/PutToDatastore.sh"
get_from_datastore_script="${datastore_ops}/GetFromDatastore.sh"
delete_from_datastore_script="${datastore_ops}/DeleteFromDatastore.sh"

# Ensure target backup datastore exists
"${mount_datastore_script}" "backup-db" "distributed" "${bucket_suffix}"

# Prepare clean local staging directory and export database archive
backup_dir="${HOME}/backups"
if [ ! -d "${backup_dir}" ]
then
	"${MKDIR}" -p "${backup_dir}"
fi

"${RM}" -rf "${backup_dir:?}/"*
websiteDB="${backup_dir}/${WEBSITE_NAME}-DB-backup.tar.gz"

cd "${backup_dir}"
"${backup_database_script}" "${websiteDB}"
cd "${backup_dir}"

if [ ! -d "${backup_dir}/${period}" ]
then
	"${MKDIR}" -p "${backup_dir}/${period}"
fi

for legacy_dump in "${backup_dir}"/*"${WEBSITE_NAME}-db"*
do
	if [ -e "${legacy_dump}" ]
	then
		"${MV}" "${legacy_dump}" "${backup_dir}/${period}/"
	fi
done

# Rotate any existing active backup archive in the datastore and upload the new archive
backup_name="${WEBSITE_NAME}-DB-backup.tar.gz"

if [ -f "${websiteDB}" ]
then
	existing_files="$("${list_from_datastore_script_2}" "backup-db" "${backup_name}" "${bucket_suffix}" | ${AWK} -F'/' '{print $NF}' | "${TR}" -d ' \r' || true)"
	if "${ECHO}" "${existing_files}" | "${GREP}" -qx "${backup_name}"
	then
		archive_target="${backup_name}.ARCHIVE.$(${DATE} +%Y%m%d%H%M%S)"
		"${move_datastore_object_script}" "backup-db" "${backup_name}" "${archive_target}" "distributed" "${bucket_suffix}"
	fi

	"${SYSTEMD_INHIBIT}" --why="Persisting database to datastore" "${put_to_datastore_script}" "backup-db" "${websiteDB}" "root" "distributed" "no" "${bucket_suffix}"
fi

# Download the uploaded archive into a verification directory and compare byte-for-byte
verify_dir="${backup_dir}/verify"
if [ ! -d "${verify_dir}" ]
then
	"${MKDIR}" -p "${verify_dir}"
else
	"${RM}" -rf "${verify_dir:?}/"*
fi

cd "${verify_dir}"
"${get_from_datastore_script}" "backup-db" "${backup_name}" "." "${bucket_suffix}"

verification_failed="0"
if [ "${BUILD_ARCHIVE_CHOICE}" != "virgin" ]
then
	if [ ! -f "${verify_dir}/${backup_name}" ] || ! "${CMP}" -s "${websiteDB}" "${verify_dir}/${backup_name}"
	then
		db_backup_label="$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-db-${period}"
		"${ECHO}" "${0} $(${DATE}): Inconsistent backup ${db_backup_label}/${backup_name}" >&2
		"${send_email_script}" "${period} database backup FAILED" "A database backup has failed (inconsistent or non existent backup)..." "ERROR"
		verification_failed="1"
	else
		"${ECHO}" "Backup verified as consistent"
	fi
fi

# Prune rotated archives older than the most recent ${max_archives} only after verification succeeds
if [ "${verification_failed}" -eq 0 ]
then
	archive_list="$("${list_from_datastore_script_2}" "backup-db" "${backup_name}" "${bucket_suffix}" | ${AWK} -F'/' '{print $NF}' | "${TR}" -d ' \r' | "${GREP}" "^${backup_name}\.ARCHIVE\." | "${SORT}" -r || true)"

	archive_count="0"
	for old_archive in ${archive_list}
	do
		archive_count="$((archive_count + 1))"
		if [ "${archive_count}" -gt "${max_archives}" ]
		then
			"${ECHO}" "Pruning old database archive (${archive_count} > ${max_archives}): ${old_archive}"
			"${delete_from_datastore_script}" "backup-db" "${old_archive}" "distributed" "${bucket_suffix}"
		fi
	done
fi

# Clean up verification artifacts and staged archive
cd "${backup_dir}"
"${RM}" -rf "${verify_dir}"
"${RM}" -f "${websiteDB}"

if [ "${verification_failed}" -ne 0 ]
then
	exit 1
fi

exit 0
