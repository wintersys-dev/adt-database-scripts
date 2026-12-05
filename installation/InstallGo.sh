#!/bin/sh
#: Name:        InstallGo.sh
#: Purpose:     This script will install the go system
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallGo.sh [options]
#:              InstallGo.sh [-h|--help]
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
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
nala_wrapper_script="${HOME}/installation/nala_wrapper.sh"
aptitude_wrapper_script="${HOME}/installation/aptitude_wrapper.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_go_script="${HOME}/runtime/installedsoftware/InstallGo.sh"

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

manager=""
options=""
tail_options=""
if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt" ]
then
	manager="${APT}"
	options="-o DPkg::Lock::Timeout=-1 -o Dpkg::Use-Pty=0 -qq -y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt-get" ]
then
	manager="${APT_GET}"
	options="-o DPkg::Lock::Timeout=-1 -o Dpkg::Use-Pty=0 -qq -y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "nala" ]
then
	manager="${nala_wrapper_script}"
	tail_options="-y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	manager="${aptitude_wrapper_script}"
	options="-y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'"
fi

export DEBIAN_FRONTEND=noninteractive
install_command="${manager} ${options} install "

count="0"
while [ ! -f /usr/bin/go ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			if [ "$("${extract_build_style_values_script}" "GO" | ${AWK} -F':' '{print $NF}')" = "repo" ]
			then
				eval ${install_command} golang-go ${tail_options}
			elif [ "$("${extract_build_style_values_script}" "GO" | ${AWK} -F':' '{print $NF}')" = "binary" ]
			then
				version="$(${CURL} https://go.dev/dl/?mode=json | ${JQ} -r '.[0].version' | "${SED}" 's/go//g'1)"
				"${WGET}" -4 -c https://dl.google.com/go/go${version}.linux-amd64.tar.gz -O - | "${TAR}" -xz -C /usr/local

				if [ ! -L /usr/bin/go ]
				then
					"${LN}" -s /usr/local/go/bin/go "${GO}"
				fi
			fi
		fi
		if [ "${BUILDOS}" = "debian" ]
		then
			if [ "$("${extract_build_style_values_script}" "GO" | ${AWK} -F':' '{print $NF}')" = "repo" ]
			then
				eval ${install_command} golang-go ${tail_options}
			elif [ "$("${extract_build_style_values_script}" "GO" | ${AWK} -F':' '{print $NF}')" = "binary" ]
			then
				version="$(${CURL} https://go.dev/dl/?mode=json | ${JQ} -r '.[0].version' | "${SED}" 's/go//g'1)"
				"${WGET}" -4 -c https://dl.google.com/go/go${version}.linux-amd64.tar.gz -O - | "${TAR}" -xz -C /usr/local

				if [ ! -L /usr/bin/go ]
				then
					"${LN}" -s /usr/local/go/bin/go "${GO}"
				fi
			fi
		fi
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/bin/go ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR GO" "I believe that go hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_go_script}"
fi
