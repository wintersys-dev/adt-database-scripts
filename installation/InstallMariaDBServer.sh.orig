#!/bin/sh
#: Name:        InstallMariaDBServer.sh
#: Purpose:     This  will install mariadb server. I considered it to be too lengthy a process
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallMariaDBServer.sh [options]
#:              InstallMariaDBServer.sh [-h|--help]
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
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_maria_db_server_script="${HOME}/runtime/installedsoftware/InstallMariaDBServer.sh"

set -x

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

BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
BUILDOS_VERSION="$("${extract_config_value_script}" 'BUILDOSVERSION')"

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
	manager="${nala_wrapper_script} --machine-type database "
	tail_options="-y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	manager="${aptitude_wrapper_script}"
	options="-y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'"
fi

export DEBIAN_FRONTEND=noninteractive
install_command="${manager} ${options} install "
purge_command="${manager} ${options} purge "
auto_remove_command="${manager} ${options} autoremove "
auto_clean_command="${manager} ${options} autoclean "

count="0"
while [ ! -f /usr/bin/mariadbd-safe ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			if [ "$("${extract_build_style_values_script}" "MARIADB" | ${AWK} -F':' '{print $NF}')" != "cloud-init" ]
			then
				mariadb_version="$("${extract_build_style_values_script}" "MARIADB" | ${AWK} -F':' '{print $NF}')"
				if [ "${mariadb_version}" = "default" ]
				then
					${install_command} mariadb-server ${tail_options}
				else
					if [ "${BUILDOS_VERSION}" = "24.04" ]
					then
						os_type="ubuntu"
						os_version="noble"
					fi
					if [ "${BUILDOS_VERSION}" = "26.04" ]
					then
						os_type="ubuntu"
						os_version="resolute"
					fi
					#At the time of writing this script doesn't support Ubuntu 26.04 so the default for the OS will have to be used
					#until such time as the script supports it and then you should be all set to use non default versions on 26.04
					"${CURL}" -LsS https://downloads.mariadb.com/MariaDB/mariadb_repo_setup | ${SUDO} ${BASH} -s -- --mariadb-server-version="mariadb-${mariadb_version}" --os-type="${os_type}" --os-version="${os_version}" --arch='amd64' --skip-maxscale
					${install_command} mariadb-server ${tail_options}
				fi
			fi
		fi

		if [ "${BUILDOS}" = "debian" ]
		then
			if [ "$("${extract_build_style_values_script}" MARIADB | "$AWK" -F':' '{print $NF}')" != "cloud-init" ]
			then
				mariadb_version=$("$extract_build_style_values_script" MARIADB | "$AWK" -F':' '{print $NF}')
				if [ "${mariadb_version}" = "default" ]
				then
					${install_command} mariadb-server ${tail_options}
				else
					if [ "${BUILDOS_VERSION}" = "26.04" ]
					then
						os_type="debian"
						os_version="trixie"
					fi
					"${CURL}" -LsS https://downloads.mariadb.com/MariaDB/mariadb_repo_setup | ${SUDO} ${BASH} -s -- --mariadb-server-version="mariadb-${mariadb_version}" --os-type="${os)type}" --os-version="${os_version}" --arch='amd64' --skip-maxscale
					${install_command} mariadb-server ${tail_options}
				fi
			fi
		fi
	fi

	if [ ! -d /var/log/mysql ]
	then
		"${MKDIR}" /var/log/mysql
		"${CHOWN}" mysql:mysql /var/log/mysql
	fi

	"${run_service_command_script}" mariadb enable
	"${run_service_command_script}" mariadb restart

	count=$((count + 1))
done

if [ ! -f /usr/bin/mariadbd-safe ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR MARIADB" "I believe that mariadb server hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_maria_db_server_script}"
fi
