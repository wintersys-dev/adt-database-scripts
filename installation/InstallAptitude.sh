#!/bin/sh
#: Name:        InstallAptitude.sh
#: Purpose:     This script will install aptitude
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallAptitude.sh [options]
#:              InstallAptitude.sh [-h|--help]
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
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_aptitude_script="${HOME}/runtime/installedsoftware/InstallAptitude.sh"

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
HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

manager=""
if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	manager="${APT_GET}"
	options="-o DPkg::Lock::Timeout=-1 -o Dpkg::Use-Pty=0 -qq -y"
fi

export DEBIAN_FRONTEND=noninteractive
install_command="${manager} ${options} install"

count="0"
while [ ! -f /usr/bin/aptitude ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			eval ${install_command} psmisc
			eval ${install_command} aptitude
		fi

		if [ "${BUILDOS}" = "debian" ]
		then
			eval ${install_command} psmisc
			eval ${install_command} aptitude
		fi
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/bin/aptitude ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR nala" "I believe that aptitude hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_aptitude_script}"
fi
