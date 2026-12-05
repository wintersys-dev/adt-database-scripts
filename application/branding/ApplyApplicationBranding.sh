#!/bin/sh
#: Name:        ApplyApplicationBranding.sh
#: Purpose:     This script will apply branding such as website name and so on instead of generic placeholders
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ApplyApplicationBranding.sh [options]
#:              ApplyApplicationBranding.sh [-h|--help]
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

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"

for applicationdir in $("${LS}" -d ${HOME}/application/branding/*/)
do
	applicationname="$(${ECHO} ${applicationdir} | ${SED} 's/\/$//' | "${AWK}" -F'/' '{print $NF}')"
	if [ "$("${check_config_value_script}" APPLICATION:${applicationname})" = "1" ]
	then
		. ${applicationdir}ApplyApplicationBranding.sh
	fi
done
