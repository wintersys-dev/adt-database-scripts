#!/bin/sh
#: Name:        InstallApplicationDB.sh
#: Purpose:     This script will install a MySQL application codebase into a MySQL Database
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallApplicationDB.sh [options]
#:              InstallApplicationDB.sh [-h|--help]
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
set -x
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
customise_my_sql_by_application_script="${HOME}/application/db/mysql/CustomiseMySQLByApplication.sh"
connect_to_my_sqldb_script="${HOME}/utilities/remote/ConnectToMySQLDB.sh"
enforce_engine_type_script="${HOME}/application/db/mysql/EnforceEngineType.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"

if [ ! -d ${HOME}/logs/installation ]
then
        "${MKDIR}" -p ${HOME}/logs/installation
fi

log_file="mysql_out_$(${DATE} | ${SED} 's/ //g')"
err_file="mysql_err_$(${DATE} | ${SED} 's/ //g')"

"${ECHO}" "Log file is at: ${HOME}/logs/installation/${log_file}"
"${ECHO}" "Error file is at: ${HOME}/logs/installation/${err_file}"

exec 1>>${HOME}/logs/installation/${log_file}
exec 2>>${HOME}/logs/installation/${err_file}

CLOUDHOST="$("${extract_config_value_script}" 'CLOUDHOST')"
DB_PORT="$("${extract_config_value_script}" 'DBPORT')"
WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
WEBSITE_NAME="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $2}')"

HOST=""

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
        HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
else
        HOST="$("${extract_config_value_script}" 'MYPUBLICIP')"
fi

DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME')"

BUILD_ARCHIVE_CHOICE="$("${extract_config_value_script}" 'BUILDARCHIVECHOICE')"

if ! "${customise_my_sql_by_application_script}"
then
        "${ECHO}" "WARNING: CustomiseMySQLByApplication.sh completed with errors (exit code: $?)." >&2
fi

if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql ]
then
        currentengine="$(${GREP} ENGINE= ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql | ${AWK} -F' ' '{print $2}' | "${HEAD}" -1)"
        # We are a mysql cluster so we need to use NDB engine type the way to do this is to modify the dump file
        "${SED}" -i "s/${currentengine}/ENGINE=INNODB /g" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql

        #Make any mods that we want first of all for self-managed and then for managed
        if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ]
        then
                "${SED}" -i 's/.*enable the sandbox mode.*//g' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/SESSION.SQL_LOG_BIN/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/GTID_PURGED/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/sql_require_primary_key/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i 's/utf8mb4_0900_ai_ci/utf8mb4_unicode_ci/g' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/^\[mysqld\]/a character-set-server = utf8mb4' /etc/mysql/my.cnf
                "${SED}" -i '/^\[mysqld\]/a collation-server = utf8mb4_bin' /etc/mysql/my.cnf
        elif [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
        then
                "${SED}" -i 's/.*sql_require_primary_key.*/SET sql_require_primary_key=0;/g' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/SESSION.SQL_LOG_BIN/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
                then
                        if [ "$(${GREP} GTID ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql)" != "" ]
                        then
                                "${SED}" -i '/GTID_PURGED/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                                "${SED}" -i 's/utf8mb4_0900_ai_ci/utf8mb4_unicode_ci/g' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                        fi
                fi
        fi

        if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
        then
                credentials_file=${HOME}/.mysql-credentials.cnf
                "${ECHO}" "[client]" > ${credentials_file}
                "${ECHO}" "user=${DB_U}" >> ${credentials_file}
                "${ECHO}" "password=${DB_P}" >> ${credentials_file}
                "${ECHO}" "port=${DB_PORT}" >> ${credentials_file}
                "${ECHO}" "host=${HOST}" >> ${credentials_file}

                if [ -f /usr/bin/mysql ]
                then
                        mysql="${MYSQL} --defaults-extra-file=${credentials_file} "
                fi

                ${mysql} -A -e "CREATE DATABASE IF NOT EXISTS ${DB_N};"
                "${SED}" -i 's/.*sql_require_primary_key.*/SET sql_require_primary_key=0;/g' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
                "${SED}" -i '/GTID_PURGED/d' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
        fi

        if "${connect_to_my_sqldb_script}" < "${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql"
        then
                "${ECHO}" "Database import completed."
        else
                "${ECHO}" "WARNING: Database import completed with errors."
        fi
elif [ "${BUILD_ARCHIVE_CHOICE}" != "virgin" ]
then
        exit
fi

#if ! "${enforce_engine_type_script}"
#then
#        "${ECHO}" "WARNING: EnforceEngineType.sh completed with errors (exit code: $?)." >&2
#fi

(
    if ! "${enforce_engine_type_script}"
	then
        "${ECHO}" "WARNING: EnforceEngineType.sh completed with errors (exit code: $?)." >&2
    fi
) &

#We can gain confidence that the installtion went OK by checking for our special marker table
if [ "$("${connect_to_my_sqldb_script}" 'show tables' "yes" "no" | "${GREP}" 'zzzz')" != "" ]
then
        "${ECHO}" "${0} $(${DATE}) : An application has been installed in the database"
        "${send_email_script}" "A new application has been installed in your database" "A new application has been installed in your database" "INFO"
        "${TOUCH}" ${HOME}/runtime/DB_APPLICATION_INSTALLED
elif [ "${BUILD_ARCHIVE_CHOICE}" != "virgin" ]
then
        "${ECHO}" "${0} $(${DATE}) : FAILED TO INSTALL DATABASE - Exiting build sequence"
fi
