#!/bin/sh
#: Name:        GetIP.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (GetIP.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       GetIP.sh [options]
#:              GetIP.sh [-h|--help]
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
store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"

if [ -f ${HOME}/EXOSCALE ]
then
	"${DHCLIENT}" 1>/dev/null 2>/dev/null
fi

private_ip_anchor="$("${extract_config_value_script}" 'VPCIPRANGE' | "${AWK}" -F'.' '{print $1}')"
"${NMCLI}" -p device show | "${GREP}" "IP4\.ADDRESS\[1\]" | "${AWK}" '{print $NF}' | "${GREP}" "^${private_ip_anchor}\." | "${SED}" "s,/.*,," | "${TAIL}" -1
"${store_config_value_script}" 'MYIP' "${IP}"
