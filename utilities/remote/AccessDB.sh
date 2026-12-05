#!/bin/sh
#: Name:        AccessDB.sh
#: Purpose:     This script will tell us if a mysql database is accessible
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       AccessDB.sh [options]
#:              AccessDB.sh [-h|--help]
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

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
get_ip_script="${HOME}/utilities/processing/GetIP.sh"

if [ -f /usr/bin/mariadb ]
then
	mysql="${MARIADB}"
else
	mysql="${MYSQL}"
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
	HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
else
	HOST="$("${get_ip_script}")"
fi

DB_PORT="$("${extract_config_value_script}" 'DBPORT')"

DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME')"

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
then
	${mysql} -A -u ${DB_U} -p${DB_P} ${DB_N} --host="${HOST}" --port="${DB_PORT}"
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
	${mysql} -A -u ${DB_U} -p${DB_P} ${DB_N} --host="${HOST}" --port="${DB_PORT}"
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
then
	export PGPASSWORD="${DB_P}" && "${PSQL}" -U ${DB_U} -h ${host} -p ${DB_PORT} ${DB_N}
fi
