#!/bin/sh
#: Name:        GetOSName.sh
#: Purpose:     This script will tell us the name of the operating system we are currently running
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       GetOSName.sh [options]
#:              GetOSName.sh [-h|--help]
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
environment_script="${HOME}/utilities/config/Environment.sh"

if [ "${1}" != "" ]
then
	buildos="${1}"
fi

if [ "${buildos}" = "" ]
then
	BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
else
	BUILDOS="${buildos}"
fi

BUILDOS_VERSION="$("${extract_config_value_script}" 'BUILDOSVERSION')"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

if [ "${BUILDOS}" = "ubuntu" ]
then
	if [ "${BUILDOS_VERSION}" = "24.04" ]
	then
		"${ECHO}" "noble"
	fi
	if [ "${BUILDOS_VERSION}" = "26.04" ]
	then
		"${ECHO}" "resolute"
	fi
fi

if [ "${BUILDOS}" = "debian" ]
then
	if [ "${BUILDOS_VERSION}" = "13" ]
	then
		"${ECHO}" "trixie"
	fi
	if [ "${BUILDOS_VERSION}" = "14" ]
	then
		"${ECHO}" "forky"
	fi
	if [ "${BUILDOS_VERSION}" = "15" ]
	then
		"${ECHO}" "duke"
	fi
fi
