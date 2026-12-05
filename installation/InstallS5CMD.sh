#!/bin/sh
#: Name:        InstallS5CMD.sh
#: Purpose:     Install the s3cmd tool for manipulating the Datastores
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallS5CMD.sh [options]
#:              InstallS5CMD.sh [-h|--help]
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
check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"
install_go_script="${HOME}/installation/InstallGo.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_s5_cmd_script="${HOME}/runtime/installedsoftware/InstallS5CMD.sh"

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

cwd="$(${PWD})"

count="0"
while [ ! -f /usr/bin/s5cmd ] && [ "${count}" -lt "5" ]
do
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		if [ "$("${check_build_style_script}" 'DATASTORETOOL:s5cmd:binary')" = "1" ]
		then
			cd /opt
			"${WGET}" "$(${WGET} -q -O - https://api.github.com/repos/peak/s5cmd/releases/latest  | ${JQ} -r '.assets[] | select (.name | contains ("amd64"))'.browser_download_url)"
			"${DPKG}" -i /opt/s5cmd_*_linux_amd64.deb
			"${RM}" /opt/s5cmd_*_linux_amd64.deb
			cd ${cwd}
		fi
		if [ "$("${check_build_style_script}" 'DATASTORETOOL:s5cmd:source')" = "1" ]
		then
			"${install_go_script}" ${BUILDOS}
			cd /opt
			GOBIN=$("${PWD}") "${GO}" install github.com/peak/s5cmd/v2@latest
			"${MV}" /opt/s5cmd "${S5CMD}"
			cd ${cwd}
		fi
	fi
	if [ "${BUILDOS}" = "debian" ]
	then
		if [ "$("${check_build_style_script}" 'DATASTORETOOL:s5cmd:binary')" = "1" ]
		then
			cd /opt
			"${WGET}" "$(${WGET} -q -O - https://api.github.com/repos/peak/s5cmd/releases/latest  | ${JQ} -r '.assets[] | select (.name | contains ("amd64"))'.browser_download_url)"
			"${DPKG}" -i /opt/s5cmd_*_linux_amd64.deb
			"${RM}" /opt/s5cmd_*_linux_amd64.deb
			cd ${cwd}
		fi
		if [ "$("${check_build_style_script}" 'DATASTORETOOL:s5cmd:source')" = "1" ]
		then
			"${install_go_script}" ${BUILDOS}
			cd /opt
			GOBIN=$("${PWD}") "${GO}" install github.com/peak/s5cmd/v2@latest
			"${MV}" /opt/s5cmd "${S5CMD}"
			cd ${cwd}
		fi
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/bin/s5cmd ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR S5CMD" "I believe that s5cmd hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_s5_cmd_script}"
fi
