#!/bin/sh
#: Name:        InstallDatabaseServer.sh
#: Purpose:     This script installs the CLI database client for our database. This
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallDatabaseServer.sh [options]
#:              InstallDatabaseServer.sh [-h|--help]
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

if [ ! -d ${HOME}/logs/installation ]
then
        "${MKDIR}" ${HOME}/logs/installation
fi

software_file="${HOME}/runtime/software.dat"
if [ ! -f "${software_file}" ] || [ ! -r "${software_file}" ]
then
        "${ECHO}" "Error: Cannot read software configuration file at ${software_file}" >&2
        exit 1
fi

driver="nala"

if [ "$(${AWK} -F':' '/^MARIADB:tarball/' "${software_file}" 2>/dev/null | "${TR}" -d ' ')" != "" ]
then
        driver="tarball"
fi

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
install_maria_db_server_script="${HOME}/installation/mariadb/InstallMariaDB.sh"
install_my_sql_server_script="${HOME}/installation/InstallMySQLServer.sh"
install_postgres_script="${HOME}/installation/InstallPostgres.sh"
initialise_database_script="${HOME}/services/database/InitialiseDatabase.sh"
install_application_db_script="${HOME}/application/InstallApplicationDB.sh"
purge_maria_db_server_script="${HOME}/installation/mariadb/PurgeMaria.sh"
purge_mysql_db_server_script="${HOME}/installation/mysql/PurgeMySQLDB.sh"
purge_postgres_db_server_script="${HOME}/installation/mysql/PurgePostgresDB.sh"





if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ]
then
        "${purge_maria_db_server_script}" --remove-data
        "${install_maria_db_server_script}" --driver tarball --version 11.8.10 --port 2035 --bind-address 0.0.0.0 
        
        #--bypass-cache #beware of billing if you switch on cache
#./InstallMariaDB.sh --driver nala    --version 11.8.10 --port 2035 --bind-address 0.0.0.0
#./InstallMariaDB.sh --driver nix     --version 11.8.10 --port 2035 --bind-address 0.0.0.0
#./InstallMariaDB.sh --driver tarball --version 11.8.10 --client-only

fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ]
then

        "${purge_mysql_db_server_script}" --remove-data

        "${install_mysql_db_server_script}" --driver tarball --version 9.7.4 --port 2035 --bind-address 0.0.0.0


fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres)" = "1" ]
then
        "${purge_postgres_db_server_script}" --remove data
        #there's no tarball for postgres
         "${install_postgres_db_server_script}" nala--version 17 --port 5432 --bind-address 0.0.0.0
     
#./InstallPostgres.sh --driver nala    --version 17   --port 5432 --bind-address 0.0.0.0
#./InstallPostgres.sh --driver tarball --version 17.4 --client-only

fi

"${initialise_database_script}"
"${install_application_db_script}"

"${TOUCH}" ${HOME}/runtime/DATABASE_SERVER_INSTALLED
