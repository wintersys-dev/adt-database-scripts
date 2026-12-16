#!/bin/sh
#: Name:        InstallPostgresClient.sh
#: Purpose:     This  will install postgres server
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallPostgresClient.sh [options]
#:              InstallPostgresClient.sh [-h|--help]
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
install_postgres_client_script="${HOME}/runtime/installedsoftware/InstallPostgresClient.sh"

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
	manager="${nala_wrapper_script} --machine-type database "
	tail_options="-y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	manager="${aptitude_wrapper_script}"
	options="-y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'"
fi

export DEBIAN_FRONTEND=noninteractive
install_command="${manager} ${options} install "
update_command="${manager} ${options} update "

count="0"
while [ ! -f /usr/bin/psql ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			if [ "$("${extract_build_style_values_script}" "POSTGRES" | ${AWK} -F':' '{print $NF}')" != "cloud-init" ]
			then
				postgres_version="$("${extract_build_style_values_script}" "POSTGRES" | ${AWK} -F':' '{print $NF}')"

				if [ "${postgres_version}" = "default" ]
				then
					${update_command}
					${install_command} postgresql-client ${tail_options}
					elste
					${install_command} postgresql-common ${tail_options}
					"${ECHO}" "yes" | /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh
					${install_command} curl ca-certificates ${tail_options}
					"${INSTALL}" -d /usr/share/postgresql-common/pgdg
					"${CURL}" -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc --fail https://www.postgresql.org/media/keys/ACCC4CF8.asc
					. /etc/os-release
					${update_command}}
					${install_command} postgresql-client-${postgres_version} ${tail_options}
				fi
			fi
			"${run_service_command_script}" postgresql restart
		fi

		if [ "${BUILDOS}" = "debian" ] && [ ! -f /usr/lib/postgresql ]
		then
			if [ "$("${extract_build_style_values_script}" "POSTGRES" | ${AWK} -F':' '{print $NF}')" != "cloud-init" ]
			then
				postgres_version="$("${extract_build_style_values_script}" "POSTGRES" | ${AWK} -F':' '{print $NF}')"

				if [ "${postgres_version}" = "default" ]
				then
					${update_command}
					${install_command} postgresql-client ${tail_options}
				else
					${install_command} postgresql-common ${tail_options}
					"${YES}" | /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh
					${install_command} curl ca-certificates ${tail_options}
					"${INSTALL}" -d /usr/share/postgresql-common/pgdg
					"${CURL}" -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc --fail https://www.postgresql.org/media/keys/ACCC4CF8.asc
					. /etc/os-release
					${update_command}
					${install_command} postgresql-client-${postgres_version} ${tail_options}
				fi
			fi
			"${run_service_command_script}" postgresql restart
		fi
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/bin/psql ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR POSTGRES" "I believe that postgres client hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_postgres_client_script}"
fi
