#!/bin/sh
#: Name:        UpdateSoftware.sh
#: Purpose:     This will update the software
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       UpdateSoftware.sh [options]
#:              UpdateSoftware.sh [-h|--help]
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
update_and_upgrade_script="${HOME}/installation/UpdateAndUpgrade.sh"

BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"

if [ "$("${check_config_value_script}" BUILDOS:ubuntu)" = "1" ] || [ "$("${check_config_value_script}" BUILDOS:debian)" = "1" ]
then
	"${update_and_upgrade_script}" ${BUILDOS}
fi

for script in $("${FIND}" ${HOME}/runtime/installedsoftware/ -name "*.sh" -print | "${AWK}" -F'/' '{print $NF}')
do
	/bin/sh ${HOME}/installation/${script} ${BUILDOS}
done

"${SHUTDOWN}" -r now
