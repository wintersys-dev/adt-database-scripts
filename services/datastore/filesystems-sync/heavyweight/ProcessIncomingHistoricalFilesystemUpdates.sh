#!/bin/sh
#: Name:        ProcessIncomingHistoricalFilesystemUpdates.sh
#: Purpose:     When a new machine is deployed (as the result of an autoscaling event)
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ProcessIncomingHistoricalFilesystemUpdates.sh [options]
#:              ProcessIncomingHistoricalFilesystemUpdates.sh [-h|--help]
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

get_ip_script="${HOME}/utilities/processing/GetIP.sh"
list_from_datastore_script="${HOME}/services/datastore/operations/ListFromDatastore.sh"
get_from_datastore_script="${HOME}/services/datastore/operations/GetFromDatastore.sh"

target_directory="${1}"
bucket_type="${2}"

machine_ip="$("${get_ip_script}")"
additions_present="0"
deletions_present="0"

if [ "$("${list_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/additions/" "${target_directory}")" != "" ]
then
	additions_present="1"
fi

if [ "$("${list_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/deletions/" "${target_directory}")" != "" ]
then
	deletions_present="1"
fi

if [ "${additions_present}" = "1" ]
then
	additions="$("${list_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/additions/" "${target_directory}")"
	for addition in ${additions}
	do
		"${get_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/additions/${addition}" "${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions"  "${target_directory}"
	done
fi

if [ "${deletions_present}" = "1" ]
then
	deletions="$("${list_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/deletions/" "${target_directory}")"
	for deletion in ${deletions}
	do
		"${get_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/historical/deletions/${deletion}" "${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions" "${target_directory}"
	done
fi

if [ "${deletions_present}" = "1" ]
then
	archives="$(${LS} -I processed ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions)"
	audit_header="not done"
	for archive in ${archives}
	do
		if [ "$(${ECHO} ${archive} | ${GREP} "${machine_ip}")" = "" ] && [ ! -f ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions/processed/${archive} ]
		then
			if [ "${audit_header}" = "not done" ]
			then
				"${ECHO}" "======================================================================"  >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
				"${ECHO}" "FILES REMOVED THIS TIME  ($(${DATE}))" >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
				"${ECHO}" "======================================================================"  >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
				"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
				audit_header="done"
			fi
			"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
			"${ECHO}" "Removed files from this machine's filesystem from archive: ${archive}" >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
			"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/deletions.log
			"${CAT}" ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions/${archive} >> ${HOME}/runtime/filesystem_sync/audit/deletions.log

			"${XARGS}" rm < ${HOME}/runtime/filesystem_sync/${bucket_type}/incoming/deletions/${archive}
			if [ "$?" != "0" ]
			then
				for file in $("${CAT}" ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions/${archive})
				do
					"${RM}" ${file} 2>/dev/null
				done
			fi
		fi
		"${CP}" ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions/${archive} ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/deletions/processed/${archive}
	done
	"${FIND}" ${target_directory} -type d -empty -delete
	"${FIND}" ${target_directory}1 -type d -empty -delete
fi

if [ "${additions_present}" = "1" ]
then
	archives="$(${LS} -I processed ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions)"
	audit_header="not done"
	for archive in ${archives}
	do
		if [ "$(${ECHO} ${archive} | ${GREP} "${machine_ip}")" = "" ] &&  [ ! -f ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/processed/${archive} ]
		then
			if [ "${audit_header}" = "not done" ]
			then
				"${ECHO}" "======================================================================"  >> ${HOME}/runtime/filesystem_sync/audit/additions.log
				"${ECHO}" "FILES ADDED THIS TIME  ($(${DATE}))" >> ${HOME}/runtime/filesystem_sync/audit/additions.log
				"${ECHO}" "======================================================================"  >> ${HOME}/runtime/filesystem_sync/audit/additions.log
				"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/additions.log
				audit_header="done"
			fi

			"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/additions.log
			"${ECHO}" "Added files to this machine's filesystem from archive ${archive}" >> ${HOME}/runtime/filesystem_sync/audit/additions.log
			"${ECHO}" "" >> ${HOME}/runtime/filesystem_sync/audit/additions.log
			"${TAR}" tvfz ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/${archive}  | "${SED}" 's:^:^/:g' >> ${HOME}/runtime/filesystem_sync/audit/additions.log
			"${TAR}" xvfpz ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/${archive} -C / --same-owner --same-permissions
			root_dirs="$(${TAR} tvfpz ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/${archive} | ${AWK} -F'/' '{print $5}' | "${UNIQ}")"
			for root_dir in ${root_dirs}
			do
				"${CHOWN}" -R www-data:www-data ${target_directory}/${root_dir}
				"${CHOWN}" -R www-data:www-data ${target_directory}1/${root_dir}
				"${FIND}" ${target_directory}/${root_dir} -type d -exec chmod 755 {} +
				"${FIND}" ${target_directory}1/${root_dir} -type d -exec chmod 755 {} +
				"${FIND}" ${target_directory}/${root_dir} -type f -exec chmod 644 {} +
				"${FIND}" ${target_directory}1/${root_dir} -type f -exec chmod 644 {} +
			done
		fi
		"${CP}" ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/${archive} ${HOME}/runtime/filesystem_sync/${bucket_type}/historical/incoming/additions/processed/${archive}
	done
fi
