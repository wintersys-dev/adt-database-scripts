#!/bin/sh
#: Name:        DeleteFromDatastore.sh
#: Purpose:     This abstracts the deleting of a file so that ultimate implementation is
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       DeleteFromDatastore.sh [options]
#:              DeleteFromDatastore.sh [-h|--help]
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

extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
delete_from_datastore_script="${HOME}/services/datastore/operations/DeleteFromDatastore.sh"

bucket_type="${1}"
file_to_delete="${2}"
mode="${4}"
additional_specifier="${3}"

if [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "tool" ]
then
	"${delete_from_datastore_script}" "${bucket_type}" "${file_to_delete}" "${mode}" "${additional_specifier}"
elif [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "lightweight" ] ||  [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | "${AWK}" -F':' '{print $NF}')" = "heavyweight" ]
then
	if [ -f /var/lib/adt-config/${file_to_delete} ]
	then
		"${RM}" /var/lib/adt-config/${file_to_delete}
	fi
	if [ -d /var/lib/adt-config/${file_to_delete} ]
	then
		if [ "${recursive}" = "yes" ]
		then
			"${RM}" -r /var/lib/adt-config/${file_to_delete}
		else
			"${RMDIR}" /var/lib/adt-config/${file_to_delete}
		fi
	fi
fi
