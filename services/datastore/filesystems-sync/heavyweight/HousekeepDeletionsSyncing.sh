#!/bin/sh
#: Name:        HousekeepDeletionsSyncing.sh
#: Purpose:     Keep addition archives around for 5 minutes (300 seconds)
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       HousekeepDeletionsSyncing.sh [options]
#:              HousekeepDeletionsSyncing.sh [-h|--help]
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

list_from_datastore_script="${HOME}/services/datastore/operations/ListFromDatastore.sh"
delete_from_datastore_script="${HOME}/services/datastore/operations/DeleteFromDatastore.sh"

target_directory="${1}"
bucket_type="${2}"

deletions="$("${list_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/deletions/*" "${target_directory}")"

for deletion in ${deletions}
do
	current_time="$(${DATE} +%s)"
	processing_time="$(${ECHO} ${deletion} | ${AWK} -F'-' '{print $2}')"

	if [ "$((current_time - processing_time))" -gt "60" ]
	then
		"${delete_from_datastore_script}" "${bucket_type}" "filesystem-sync/${bucket_type}/deletions/${deletion}" "distributed" "${target_directory}"
	fi

done
