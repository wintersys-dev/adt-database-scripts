cat In*App*sh
#!/bin/sh
#: Name:        InstallApplicationDB.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (InstallApplicationDB.sh).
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
clone_repository_script="${HOME}/services/git/CloneRepository.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
get_from_datastore_script="${HOME}/services/datastore/operations/GetFromDatastore.sh"
apply_application_branding_script="${HOME}/application/branding/ApplyApplicationBranding.sh"
install_application_db_script="${HOME}/application/db/maria/InstallApplicationDB.sh"
install_application_db_script_2="${HOME}/application/db/mysql/InstallApplicationDB.sh"
install_application_db_script_3="${HOME}/application/db/postgres/InstallApplicationDB.sh"

set -e

archive_id="${1}"

if [ "${archive_id}" != "" ]
then
        archive_id="$(${ECHO} ${archive_id} | ${SED} 's/archive/ARCHIVE/g')"
        archive_id="$(${ECHO} .${archive_id} | ${SED} -e 's/_/-/g' -e 's/ARCHIVE-/ARCHIVE\./g')"
fi

if [ "${HOME}" = "" ]
then
        export HOME="$(cat /home/homedir.dat)"
fi

if [ "${1}" = "force" ]
then
        if [ "$("${check_config_value_script}" BUILDARCHIVECHOICE:baseline)" = "1" ]
        then
                exit
        fi

        if [ -f ${HOME}/runtime/DB_APPLICATION_INSTALLED ]
        then
                "${RM}" ${HOME}/runtime/DB_APPLICATION_INSTALLED
        fi
fi

if ( [ -f ${HOME}/runtime/DB_APPLICATION_INSTALLED ] || [ ! -f ${HOME}/runtime/DB_INITIALISED ] ) && [ "${archive_id}" = "" ]
then
        exit
fi

DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME')"

WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
APPLICATION_REPOSITORY_PROVIDER="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYPROVIDER')"
APPLICATION_REPOSITORY_OWNER="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYOWNER')"
APPLICATION_REPOSITORY_USERNAME="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYUSERNAME')"
APPLICATION_REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN')"
BASELINE_DB_REPOSITORY_NAME="$("${extract_config_value_script}" 'BASELINEDBREPOSITORY')"
WEBSITE_NAME="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $2}')"

if [ "${BUILD_ARCHIVE_CHOICE}" = "" ]
then
        BUILD_ARCHIVE_CHOICE="$("${extract_config_value_script}" 'BUILDARCHIVECHOICE' | ${TR} '[:upper:]' '[:lower:]')"
fi

if  [ -d ${HOME}/backups/installDB ]
then
        if [ -n "$(${LS} -A ${HOME}/backups/installDB)" ] 
        then
                "${RM}" -r ${HOME}/backups/installDB/* 
        fi
else
        "${MKDIR}" -p ${HOME}/backups/installDB
fi

cd ${HOME}/backups/installDB

if [ "${BUILD_ARCHIVE_CHOICE}" = "baseline" ]
then
        export REPOSITORY_TOKEN="${APPLICATION_REPOSITORY_TOKEN}"
        "${clone_repository_script}" "${BASELINE_DB_REPOSITORY_NAME}" "main" "${HOME}/backups/installDB"
        unset REPOSITORY_TOKEN

        if [ -f ${HOME}/backups/installDB/applicationDB.sql ]
        then
                "${MV}" ${HOME}/backups/installDB/applicationDB.sql ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
        elif [ -f ${HOME}/backups/installDB/applicationDB.psql ]
        then
                "${MV}" ${HOME}/backups/installDB/applicationDB.psql ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql
        else
                "${ECHO}" "Counldn't find a suitable database file baseline. Have got to die"
                "${send_email_script}" "INSTALLATION ERROR" "Couldn't find a suitable database file baseline" "ERROR"
                exit
        fi
elif [ "${BUILD_ARCHIVE_CHOICE}" != "virgin" ]
then
        "${get_from_datastore_script}" "backup-db" "${WEBSITE_NAME}-DB-backup.tar.gz${archive_id}" "." "${BUILD_ARCHIVE_CHOICE}"

        if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}-DB-backup.tar.gz${archive_id} ]
        then
                "${TAR}" xvfz ${HOME}/backups/installDB/${WEBSITE_NAME}-DB-backup.tar.gz${archive_id} -C ${HOME}/backups/installDB
                "${RM}" ${HOME}/backups/installDB/${WEBSITE_NAME}-DB-backup.tar.gz${archive_id}
        fi
        if [ -f ${HOME}/backups/installDB/applicationDB.sql ]
        then
                "${MV}" ${HOME}/backups/installDB/applicationDB.sql ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
        elif [ -f ${HOME}/backups/installDB/applicationDB.psql ]
        then
                "${MV}" ${HOME}/backups/installDB/applicationDB.psql ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql
        else
                "${ECHO}" "Counldn't find a suitable database file backup. Have got to die"
                "${send_email_script}" "INSTALLATION ERROR" "Couldn't find a suitable database file backup" "ERROR"
                exit
        fi
fi

if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql ] && [ "$(${TAIL} -n 1 ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql | ${GREP} 'zzzz')" = "" ]
then
        "${ECHO}" "Counldn't find a suitable database file. have got to die"
        "${send_email_script}" "INSTALLATION ERROR" "Couldn't find a suitable database dump file to install" "ERROR"
        exit
fi

if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql ] && [ "$(${TAIL} -n 1 ${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql | ${GREP} 'zzzz')" = "" ]
then
        "${ECHO}" "Counldn't find a suitable database file. have got to die"
        "${send_email_script}" "INSTALLATION ERROR" "Couldn't find a suitable database dump file to install" "ERROR"
        exit
fi

cd ${HOME}

#Apply the application branding that we need for this deployment and then install the archive we have obtained as our database
if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
then
        "${apply_application_branding_script}"
        "${install_application_db_script}"

fi
if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
        "${apply_application_branding_script}"
        "${install_application_db_script_2}"
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
then
        "${apply_application_branding_script}"
        "${install_application_db_script_3}"
fi

# We reckon all is good if this file exists
if [ ! -f ${HOME}/runtime/DB_APPLICATION_INSTALLED ]
then
        "${send_email_script}" "DATABASE IMPORT ERROR" "The application database  didn't import correctly into the database system" "ERROR"
fi
