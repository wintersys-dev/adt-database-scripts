#!/bin/sh
#: Name:        ConnectToReverseProxyVPS.sh
#: Purpose:     Connect to the  Reverse proxy machine (linux)
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ConnectToReverseProxyVPS.sh [options]
#:              ConnectToReverseProxyVPS.sh [-h|--help]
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
list_from_datastore_script="${HOME}/services/datastore/config/wrapper/ListFromDatastore.sh"

command="${1}"
arg="${2}"
arg1="${3}"
arg2="${4}"
arg3="${5}"

SERVER_USER="$("${extract_config_value_script}" 'SERVERUSER')"
SSH_PORT="$("${extract_config_value_script}" 'SSHPORT')"
ALGORITHM="$("${extract_config_value_script}" 'ALGORITHM')"
BUILD_IDENTIFIER="$("${extract_config_value_script}" 'BUILDIDENTIFIER')"

ips="$("${list_from_datastore_script}" "config" "reverseproxyips/*")"

if [ "${ips}" != "" ]
then
	for ip in ${ips}
	do
		"${ECHO}" "Do you want to connect to webserver with ip address ${ip} (Y|N)"
		read response
		if [ "$(${ECHO} 'Y y' | "${GREP}" ${response})" != "" ]
		then
			if [ "${command}" != "" ]
			then
				"${SSH}" -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -i ${HOME}/.ssh/id_${ALGORITHM}_AGILE_DEPLOYMENT_BUILD_KEY_${BUILD_IDENTIFIER} -p ${SSH_PORT} ${SERVER_USER}@${ip} "${command}" "${arg}" "${arg1}" "${arg2}" "${arg3}"
			else
				"${SSH}" -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -i ${HOME}/.ssh/id_${ALGORITHM}_AGILE_DEPLOYMENT_BUILD_KEY_${BUILD_IDENTIFIER} -p ${SSH_PORT} ${SERVER_USER}@${ip}
			fi
			exit
		fi
	done
fi
