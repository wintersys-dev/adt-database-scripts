#!/bin/sh
#: Name:        ListFromDatastore.sh
#: Purpose:     This abstracts the listing of a file so that ultimate implementation is
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ListFromDatastore.sh [options]
#:              ListFromDatastore.sh [-h|--help]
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
list_from_datastore_script="${HOME}/services/datastore/operations/ListFromDatastore.sh"

bucket_type="${1}"
file_to_list="${2}"
additional_specifier="${3}"

if [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "tool" ]
then
	"${list_from_datastore_script}" "${bucket_type}" "${file_to_list}" "${additional_specifier}"
elif [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "lightweight" ] || [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | "${AWK}" -F':' '{print $NF}')" = "heavyweight" ]
then
	file_to_list="$(${ECHO} "${file_to_list}" | ${SED} 's/\*//g')"
	if [ -f /var/lib/adt-config/${file_to_list} ] || [ -d /var/lib/adt-config/${file_to_list} ]
	then
		"${LS}" /var/lib/adt-config/${file_to_list} | "${AWK}" -F'/' '{print $NF}'
	fi
fi
