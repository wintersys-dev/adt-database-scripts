#!/bin/sh
#: Name:        InstallDatabaseServer.sh
#: Purpose:     Purges any pre-installed database packages and installs the selected database server (MariaDB, MySQL, or PostgreSQL).
#: Author:      Peter Winter
#: Date:        19/12/2026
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
#set -x
set -e

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
        "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
        exit 0
fi

if [ -r /home/homedir.dat ]
then
        HOME="$("${CAT:-/bin/cat}" /home/homedir.dat)"
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

"${MKDIR:-/bin/mkdir}" -p "${HOME}/logs/installation" "${HOME}/runtime"

software_file="${HOME}/runtime/software.dat"
if [ ! -f "${software_file}" ] || [ ! -r "${software_file}" ]
then
        "${ECHO:-/bin/echo}" "Error: Cannot read software configuration file at ${software_file}" >&2
        exit 1
fi

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"

DB_PORT="$("${extract_config_value_script}" 'DBPORT' 2>/dev/null || true)"

install_maria_db_server_script="${HOME}/installation/mariadb/InstallMariaDB.sh"
install_mysql_server_script="${HOME}/installation/mysql/InstallMySQLServer.sh"
install_postgres_script="${HOME}/installation/postgres/InstallPostgres.sh"
initialise_database_script="${HOME}/services/database/InitialiseDatabase.sh"
install_application_db_script="${HOME}/application/InstallApplicationDB.sh"
purge_maria_db_server_script="${HOME}/installation/mariadb/PurgeMariaDB.sh"
purge_mysql_db_server_script="${HOME}/installation/mysql/PurgeMySQLDB.sh"
purge_postgres_db_server_script="${HOME}/installation/postgres/PurgePostgresDB.sh"

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS || true)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria || true)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"


        version="$("${AWK:-/usr/bin/awk}" -F':' '/^MARIADB:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
       
        if [ "${version}" = "" ]
        then
                version="12.3.4"
        fi
        "${purge_maria_db_server_script}" --remove-data
        "${install_maria_db_server_script}" --driver "${driver}" --version ${version} --port "${DB_PORT:-3306}" --bind-address 0.0.0.0
        #--bypass-cache #beware of billing if you switch on cache
        #./InstallMariaDB.sh --driver nala    --version 11.8.10 --port 2035 --bind-address 0.0.0.0
        #./InstallMariaDB.sh --driver tarball --version 11.8.10 --client-only
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS || true)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL || true)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"

        version="$("${AWK:-/usr/bin/awk}" -F':' '/^MYSQL:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
        
        if [ "${version}" = "" ]
        then
                version="9.7.4.1"
        fi
        
        "${purge_mysql_db_server_script}" --remove-data
        "${install_mysql_server_script}" --driver "${driver}" --version "${version}" --port "${DB_PORT:-3306}" --bind-address 0.0.0.0
        #./InstallMariaDB.sh --driver nala    --version 9.7.4 --port 2035 --bind-address 0.0.0.0
        #./InstallMariaDB.sh --driver nix     --version 9.7.4 --port 2035 --bind-address 0.0.0.0
        #./InstallMariaDB.sh --driver tarball --version 9.7.4 --client-only
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS || true)" = "0" ] && [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres || true)" = "1" ]
then
        driver="nala"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:tarball/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="tarball"
        [ -n "$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:source/' "${software_file}" 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')" ] && driver="source"

        version="$("${AWK:-/usr/bin/awk}" -F':' '/^Postgres:version/' "${software_file}" | "${AWK:-/usr/bin/awk}" -F':' '{print $NF}' 2>/dev/null | "${TR:-/usr/bin/tr}" -d ' ')"
        
        if [ "${version}" = "" ]
        then
                version="18"
        fi
        
        "${purge_postgres_db_server_script}" --remove-data
        "${install_postgres_script}" --driver "${driver}" --version "${version}" --port "${DB_PORT:-5432}" --bind-address 0.0.0.0
        #./InstallPostgres.sh --driver nala    --version 17   --port 5432 --bind-address 0.0.0.0
        #./InstallPostgres.sh --driver nala --version 17.4 --client-only
fi

"${initialise_database_script}"
"${install_application_db_script}"

"${TOUCH:-/usr/bin/touch}" "${HOME}/runtime/DATABASE_SERVER_INSTALLED"

