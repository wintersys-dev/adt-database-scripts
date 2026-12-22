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


if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"


        version="$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
       
        if [ "${version}" = "" ]
        then
                version="12.3.4"
        fi
		
		"${install_maria_db_client_script}" --driver "${driver}" --version "${version}" --client-only
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"

        version="$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
        
        if [ "${version}" = "" ]
        then
                version="9.7.4.1"
        fi
	
		"${install_my_sql_client_script}" --driver "${driver}" --version "${version}" --client-only
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ] && [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"

        version="$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
        
        if [ "${version}" = "" ]
        then
                version="18"
        fi
	
		"${install_postgres_client_script}" --driver "${driver}" --version "${version}" --client-only
fi

"${TOUCH}" ${HOME}/runtime/DATABASE_CLIENT_INSTALLED

