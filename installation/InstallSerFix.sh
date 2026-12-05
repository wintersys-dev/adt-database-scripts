#!/bin/sh
#: Name:        InstallSerFix.sh
#: Purpose:     Fixes wordpress serialisation issue
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallSerFix.sh [options]
#:              InstallSerFix.sh [-h|--help]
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
send_email_script="${HOME}/services/email/SendEmail.sh"
install_ser_fix_script="${HOME}/runtime/installedsoftware/InstallSerFix.sh"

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
while [ ! -f /usr/local/bin/serfix ] && [ "${count}" -lt "5" ]
do
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		tarball_url="$(${CURL} -L https://api.github.com/repos/astockwell/serfix/releases/latest | ${JQ} -r '.tarball_url')"
		#If the original repo was to not be available use a secondary one
		if [ "${tarball_url}" = "" ]
		then
			tarball_url="$(${CURL} -L https://api.github.com/repos/adt-demos/serfix/releases/latest | ${JQ} -r '.tarball_url')"
		fi
		cd /opt
		"${WGET}" -c ${tarball_url} -O- | "${TAR}" -xz

		for stock_dir in /opt/astock*
		do
			if [ -d "${stock_dir}" ]
			then
				cd ${stock_dir}
				break
			fi
		done

		for adt_dir in /opt/adt-*
		do
			if [ -d "${adt_dir}" ]
			then
				cd ${adt_dir}
				break
			fi
		done

		"${GO}" build serfix.go
		"${MV}" serfix /usr/local/bin
		"${CHMOD}" 755 /usr/local/bin/serfix
		cd ${cwd}
	fi

	if [ "${BUILDOS}" = "debian" ]
	then
		tarball_url="$(${CURL} -L https://api.github.com/repos/astockwell/serfix/releases/latest | ${JQ} -r '.tarball_url')"
		#If the original repo was to not be available use a secondary one
		if [ "${tarball_url}" = "" ]
		then
			tarball_url="$(${CURL} -L https://api.github.com/repos/adt-demos/serfix/releases/latest | ${JQ} -r '.tarball_url')"
		fi

		cd /opt
		"${WGET}" -c ${tarball_url} -O- | "${TAR}" -xz

		for stock_dir in /opt/astock*
		do
			if [ -d "${stock_dir}" ]
			then
				cd ${stock_dir}
				break
			fi
		done

		for adt_dir in /opt/adt-*
		do
			if [ -d "${adt_dir}" ]
			then
				cd ${adt_dir}
				break
			fi
		done

		"${GO}" build serfix.go
		"${MV}" serfix /usr/local/bin
		"${CHMOD}" 755 /usr/local/bin/serfix
		cd ${cwd}
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/local/bin/serfix ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR SERFIX" "I believe that serfix hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_ser_fix_script}"
fi
