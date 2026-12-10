#!/bin/sh
#: Name:        ConnectToPostgresDB.sh
#: Purpose:     Connect to the remote Postgres database and execute a query if
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ConnectToPostgresDB.sh [options]
#:              ConnectToPostgresDB.sh [-h|--help]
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
get_ip_script="${HOME}/utilities/processing/GetIP.sh"
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"

SERVER_USER="$("${extract_config_value_script}" 'SERVERUSER')"
SERVER_USER_PASSWORD="$("${extract_config_value_script}" 'SERVERUSERPASSWORD')"

SUDO="${ECHO} ${SERVER_USER_PASSWORD} | ${SUDO} -S "

sql_command="${1}"
raw="${2}"
override_db="${3}"

DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME' | "${TR}" '[:upper:]' '[:lower:]')"



if [ "$(${ECHO} ${sql_command} | ${GREP} -i 'CREATE DATABASE')" != "" ] || [ "$("${ECHO}" ${sql_command} | "${GREP}" -i 'DROP DATABASE')" != "" ]
then
        DB_N="template1"
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
        HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
        export PGSSLMODE=verify-full
        export PGSSLROOTCERT="${HOME}/runtime/DBaaS_CERT"
else
        HOST="$("${get_ip_script}")"
        HOST2="$("${get_public_ip_script}")"
        export PGSSLMODE=require
fi

if [ "${HOST}" = "" ] && [ "${HOST2}" = "" ]
then
        HOST="127.0.0.1"
fi

if [ "${sql_command}" = "dbaas-init" ]
then
        if [ "${override_db}" != "" ]
        then
                DB_N="${override_db}"
        fi

        DB_U_super="$("${extract_config_value_script}" 'DBUSERNAMEsuper')"
        DB_P_super="$("${extract_config_value_script}" 'DBPASSWORDsuper')"


        if [ "${DB_U_super}" != "" ] && [ "${DB_P_super}" != "" ] 
        then
                DB_U="${DB_U_super}"
                DB_P="${DB_P_super}"
        fi

        sql_command=""
fi

DB_PORT="$("${extract_config_value_script}" 'DBPORT')"
export PGPASSWORD=${DB_P}

if [ "${raw}" != "raw" ]
then
        if [ "${sql_command}" != "" ]
        then
                "${PSQL}" -U ${DB_U} -h ${HOST} -p ${DB_PORT} ${DB_N} -c "${sql_command}"
                if [ "$?" != "0" ]
                then
                        "${PSQL}" -U ${DB_U} -h ${HOST2} -p ${DB_PORT} ${DB_N} -c "${sql_command}"
                fi
        else
                "${PSQL}" -U ${DB_U} -h ${HOST} -p ${DB_PORT} ${DB_N}
                if [ "$?" != "0" ]
                then
                        "${PSQL}" -U ${DB_U} -h ${HOST2} -p ${DB_PORT} ${DB_N}
                fi
        fi
else
        if [ "${sql_command}" != "" ]
        then
                "${PSQL}" -t -U ${DB_U} -h ${HOST} -p ${DB_PORT} ${DB_N} -c "${sql_command}"
                if [ "$?" != "0" ]
                then
                        "${PSQL}" -t -U ${DB_U} -h ${HOST2} -p ${DB_PORT} ${DB_N} -c "${sql_command}"
                fi
        else
                "${PSQL}" -U ${DB_U} -h ${HOST} -p ${DB_PORT} ${DB_N}
                if [ "$?" != "0" ]
                then
                        "${PSQL}" -U ${DB_U} -h ${HOST2} -p ${DB_PORT} ${DB_N}
                fi
        fi
fi
