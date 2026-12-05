#!/bin/sh
#: Name:        PutToDatastore.sh
#: Purpose:     This abstracts the putting of a file so that ultimate implementation is
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       PutToDatastore.sh [options]
#:              PutToDatastore.sh [-h|--help]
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
put_to_datastore_script="${HOME}/services/datastore/operations/PutToDatastore.sh"

bucket_type="${1}"
file_to_put="${2}"
place_to_put="${3}"
mode="${4}"
delete="${5}"
additional_specifier="${6}"

if [ "${place_to_put}" = "root" ]
then
	place_to_put=""
fi

if [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "tool" ]
then
	"${put_to_datastore_script}" "${bucket_type}" "${file_to_put}" "${place_to_put}" "${mode}" "${delete}" "${additional_specifier}"
elif [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "lightweight" ] ||  [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | "${AWK}" -F':' '{print $NF}')" = "heavyweight" ]
then
	if [ ! -d /var/lib/adt-config/${place_to_put} ]
	then
		"${MKDIR}" -p /var/lib/adt-config/${place_to_put}
	fi

	if [ -f ${file_to_put} ]
	then
		"${CP}" ${file_to_put} /var/lib/adt-config/${place_to_put}
	else
		if [ "${place_to_put}" != "" ]
		then
			"${TOUCH}" /var/lib/adt-config/${place_to_put}/${file_to_put}
		else
			"${TOUCH}" /var/lib/adt-config/${file_to_put}
		fi
	fi
fi
