#!/bin/sh
#: Name:        InstallDatabaseClient.sh
#: Purpose:     This script installs the CLI database client for our database. This
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallDatabaseClient.sh [options]
#:              InstallDatabaseClient.sh [-h|--help]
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
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
install_maria_db_client_script="${HOME}/installation/InstallMariaDBClient.sh"
install_my_sql_client_script="${HOME}/installation/InstallMySQLClient.sh"
install_postgres_client_script="${HOME}/installation/InstallPostgresClient.sh"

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

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
then
	"${install_maria_db_client_script}" ${BUILDOS}
	"${TOUCH}" ${HOME}/runtime/DATABASE_CLIENT_INSTALLED
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
	"${install_my_sql_client_script}" ${BUILDOS}
	"${TOUCH}" ${HOME}/runtime/DATABASE_CLIENT_INSTALLED
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
then
	"${install_postgres_client_script}" ${BUILDOS}
	"${TOUCH}" ${HOME}/runtime/DATABASE_CLIENT_INSTALLED
fi
