#!/bin/sh
#: Name:        InstallDatabase.sh
#: Purpose:     This script installs the CLI database client for our database. This
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallDatabase.sh [options]
#:              InstallDatabase.sh [-h|--help]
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

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
install_database_server_script="${HOME}/installation/InstallDatabaseServer.sh"
install_database_client_script="${HOME}/installation/InstallDatabaseClient.sh"

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" != "1" ]
then
	"${install_database_server_script}"
else
	"${install_database_client_script}"
fi

"${TOUCH}" ${HOME}/runtime/DATABASE_SYSTEM_INSTALLED
