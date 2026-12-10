#!/bin/sh
#: Name:        ConnectToMySQLDB.sh
#: Purpose:     Connect to the remote MySQL or MariaDB database and execute a query if
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ConnectToMySQLDB.sh [options]
#:              ConnectToMySQLDB.sh [-h|--help]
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

SERVER_USER="$("${extract_config_value_script}" 'SERVERUSER')"
SERVER_USER_PASSWORD="$("${extract_config_value_script}" 'SERVERUSERPASSWORD')"
DATABASE_INSTALLATION_TYPE="$("${extract_config_value_script}" 'DATABASEINSTALLATIONTYPE')"
SUDO="${ECHO} ${SERVER_USER_PASSWORD} | ${SUDO} -S "

verify_cert=""
if [ "${DATABASE_INSTALLATION_TYPE}" = "Maria" ]
then
        mysql="${MARIADB}"
elif [ "${DATABASE_INSTALLATION_TYPE}" = "MySQL" ]
then
        mysql="${MYSQL}"
elif [ "${DATABASE_INSTALLATION_TYPE}" = "DBaaS" ]
then
        if [ -f /usr/bin/mariadb ]
        then
                mysql="${MARIADB}"
                verify_cert=" --ssl-verify-server-cert=true --ssl-ca ${HOME}/runtime/DBaaS_CERT "
        elif [ -f /usr/bin/mysql ]
        then
                mysql="${MYSQL}"
                verify_cert=" --ssl-mode=VERIFY_IDENTITY --ssl-ca ${HOME}/runtime/DBaaS_CERT "
        fi
fi

#if [ "$#" != "0" ]
#then
#       sql_command="$(${PRINTF} '%s\n' "$*" | ${SED} -e 's/ yes //g' -e 's/ no //g' -e 's/ yes//g' -e 's/ no//g' -e 's/yes$//g' -e 's/no$//g')"
#       raw="$(${PRINTF} '%s\n' "$*" | ${AWK} '{print $(NF-1)}')"
#       override_db="$(${PRINTF} '%s\n' "$*" | ${AWK} '{print $NF}')"
#fi

sql_command="${1}"
raw="${2}"
override_db="${3}"

#if you want to connect as root, create an empty file ${HOME}/runtime/root and this will trigger a root privieleged session for you.
#You will need to recreate this file which you can do with the command /bin/touch ${HOME}/runtime/root
if [ -f ${HOME}/runtime/root ]
then
        DB_U="$("${extract_config_value_script}" 'DBUSERNAME')_root"
else
        DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
fi

DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME')"

if [ "$(${ECHO} ${sql_command} | ${GREP} -i 'CREATE DATABASE')" != "" ]
then
        DB_N=""
fi

#if [ "${sql_command}" = "dbaas-init" ]
#then
#       if [ "${override_db}" = "yes" ]
#       then
#               DB_N="${override_db}"
#       else
#               DB_N=""
#       fi
#       sql_command=""
#fi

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

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
        HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
else
        if [ ! -f ${HOME}/runtime/DATABASE_IP ]
        then
                HOST="$("${get_ip_script}")"
                if [ "${HOST}" != "" ]
                then
                        "${ECHO}" ${HOST} > ${HOME}/runtime/DATABASE_IP
                fi
        else
                HOST="$(${CAT} ${HOME}/runtime/DATABASE_IP)"
        fi
fi

if [ -f ${HOME}/runtime/root ]
then
        HOST="127.0.0.1"
fi

DB_PORT="$("${extract_config_value_script}" 'DBPORT')"
credentials_file=${HOME}/.mysql-credentials.cnf
"${ECHO}" "[client]" > ${credentials_file}
"${ECHO}" "user=${DB_U}" >> ${credentials_file}
"${ECHO}" "password=${DB_P}" >> ${credentials_file}
"${ECHO}" "port=${DB_PORT}" >> ${credentials_file}
"${ECHO}" "host=${HOST}" >> ${credentials_file}

if [ "${raw}" != "yes" ]
then
        if [ "${sql_command}" != "" ]
        then

                ${mysql} --defaults-extra-file=${credentials_file}  ${verify_cert} -A ${DB_N} -e "${sql_command}"
        else
                ${mysql} --defaults-extra-file=${credentials_file}  ${verify_cert} -A ${DB_N}
        fi
else
        if [ "${sql_command}" != "" ]
        then
                ${mysql} --defaults-extra-file=${credentials_file} ${verify_cert} ${DB_N} -A -N -r -s -e "${sql_command}"
        else
                ${mysql} --defaults-extra-file=${credentials_file} ${verify_cert} ${DB_N} -A -N -r -s
        fi
fi

if [ -f ${HOME}/runtime/root ]
then
        "${RM}" ${HOME}/runtime/root
fi
