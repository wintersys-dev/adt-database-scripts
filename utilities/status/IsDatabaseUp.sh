#!/bin/sh
#: Name:        IsDatabaseUp.sh
#: Purpose:     Runs a check to see if the database is up and running
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       IsDatabaseUp.sh [options]
#:              IsDatabaseUp.sh [-h|--help]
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

connect_to_my_sqldb_script="${HOME}/utilities/remote/ConnectToMySQLDB.sh"
connect_to_postgres_db_script="${HOME}/utilities/remote/ConnectToPostgresDB.sh"
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"

if [ ! -f ${HOME}/runtime/DATABASE_READY ]
then
	exit
fi

running="0"
"${connect_to_my_sqldb_script}" "exit"
if [ "$?" = "0" ]
then
	running="1"
else
	"${connect_to_postgres_db_script}" "\q"
	if [ "$?" = "0" ]
	then
		running="1"
	else
		running="0"
	fi
fi

if [ "${running}" = "0" ]
then
	if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
	then
		"${run_service_command_script}" mariadb restart

		if [ "$?" != "0" ]
		then
			"${TOUCH}" ${HOME}/runtime/DATABASE_NOT_RUNNING
			"${ECHO}" "${0} $(${DATE}): Couldn't restart the mariadb database this is a problem that needs to be looked into"
			"${send_email_script}" "DATABASE MIGHT NOT BE RUNNING" "I think that your database might not be running" "ERROR"
		else
			"${RM}" ${HOME}/runtime/DATABASE_NOT_RUNNING
		fi
	fi

	if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
	then
		"${run_service_command_script}" mysql restart

		if [ "$?" != "0" ]
		then
			"${TOUCH}" ${HOME}/runtime/DATABASE_NOT_RUNNING
			"${ECHO}" "${0} $(${DATE}): Couldn't restart the mariadb database this is a problem that needs to be looked into"
			"${send_email_script}" "DATABASE MIGHT NOT BE RUNNING" "I think that your database might not be running" "ERROR"
		else
			"${RM}" ${HOME}/runtime/DATABASE_NOT_RUNNING
		fi
	fi
	if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
	then
		"${run_service_command_script}" postgresql restart

		if [ "$?" != "0" ]
		then
			"${TOUCH}" ${HOME}/runtime/DATABASE_NOT_RUNNING
			"${ECHO}" "${0} $(${DATE}): Couldn't restart the mariadb database this is a problem that needs to be looked into"
			"${send_email_script}" "DATABASE MIGHT NOT BE RUNNING" "I think that your database might not be running" "ERROR"
		else
			"${RM}" ${HOME}/runtime/DATABASE_NOT_RUNNING
		fi
	fi
else
	if [ -f ${HOME}/runtime/DATABASE_NOT_RUNNING ]
	then
		"${send_email_script}" "DATABASE BACK UP AND RUNNING" "I think that your database is back up and running" "ERROR"
		"${RM}" ${HOME}/runtime/DATABASE_NOT_RUNNING
	fi
fi
