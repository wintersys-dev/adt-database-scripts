#!/bin/sh
#: Name:        InstallApplicationDB.sh
#: Purpose:     This script will install an application into a postgres Database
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
set -e

HOME="$(cat /home/homedir.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
connect_to_postgres_db_script="${HOME}/utilities/remote/ConnectToPostgresDB.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"

if [ ! -d ${HOME}/logs/installation ]
then
	"${MKDIR}" -p ${HOME}/logs/installation
fi

log_file="postgres_out_$(${DATE} | ${SED} 's/ //g')"
err_file="postgres_err_$(${DATE} | ${SED} 's/ //g')"

"${ECHO}" "Log file is at: ${HOME}/logs/installation/${log_file}"
"${ECHO}" "Error file is at: ${HOME}/logs/installation/${err_file}"

exec 1>>${HOME}/logs/installation/${log_file}
exec 2>>${HOME}/logs/installation/${err_file}

DB_PORT="$("${extract_config_value_script}" 'DBPORT')"
WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
WEBSITE_NAME="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $2}')"
BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
	HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
else
	HOST=127.0.0.1
fi

#Arrange for and perform the installation of our database dump file into our postgres server
if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql ]
then
	"${SED}" -i "s/XXXXXXXXXX/${DB_U}/g" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql
	IP_MASK="$("${extract_config_value_script}" 'IPMASK')"
	"${SED}" -i "s/YYYYYYYYYY/${IP_MASK}/g" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql
	olduser="$(${GREP} 'u........u' ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql | "${SED}" 's/ /\n/g' | "${GREP}" '^u........u$' | "${HEAD}" -1)"
	if [ "${olduser}" != "" ]
	then
		"${SED}" -i "s/${olduser}/${DB_U}/g" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql
	fi
	export PGPASSWORD="${DB_P}"

	if "${connect_to_postgres_db_script}" < "${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql"
	then
    	"${ECHO}" "Database import completed."
	else
    	"${ECHO}" "WARNING: Database import completed with errors."
	fi
fi

#We can gain confidence that our database has installed correctly if our special marker table is there
if [ "$("${connect_to_postgres_db_script}" "select exists ( select 1 from information_schema.tables where table_name='zzzz');" | ${GREP} -v 'exist' | "${GREP}" -v '\-\-\-\-'  | "${GREP}" -v 'row' | "${SED}" 's/ //g')" = "t" ] || [ "${BUILD_ARCHIVE_CHOICE}" = "virgin" ]
then
	"${send_email_script}" "DATABASE INSTALLATION HAS COMPLETED" "An application has been installed in your postgres database" "INFO"
	"${TOUCH}" ${HOME}/runtime/DB_APPLICATION_INSTALLED
else
	"${ECHO}" "${0} $(${DATE}) : An application has failed to be installed in the database"
fi
