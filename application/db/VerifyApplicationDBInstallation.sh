#!/bin/sh
#: Name:        VerifyApplicationDBInstallation.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (VerifyApplicationDBInstallation.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       VerifyApplicationDBInstallation.sh [options]
#:              VerifyApplicationDBInstallation.sh [-h|--help]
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
verify_application_db_installation_script="${HOME}/application/db/maria/VerifyApplicationDBInstallation.sh"
verify_application_db_installation_script_2="${HOME}/application/db/mysql/VerifyApplicationDBInstallation.sh"
verify_application_db_installation_script_3="${HOME}/application/db/postgres/VerifyApplicationDBInstallation.sh"

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Maria)" = "1" ]
then
	if [ "$("${verify_application_db_installation_script}")" = "1" ]
	then
		"${ECHO}" "1"
	else
		"${ECHO}" "0"
	fi
fi
if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
	if [ "$("${verify_application_db_installation_script_2}")" = "1" ]
	then
		"${ECHO}" "1"
	else
		"${ECHO}" "0"
	fi
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:Postgres)" = "1" ]
then
	if [ "$("${verify_application_db_installation_script_3}")" = "1" ]
	then
		"${ECHO}" "1"
	else
		"${ECHO}" "0"
	fi
fi
