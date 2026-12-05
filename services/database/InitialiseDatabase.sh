#!/bin/sh
#: Name:        InitialiseDatabase.sh
#: Purpose:     Coordinates database installation and initialisation across self-managed and DBaaS providers.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialiseDatabase.sh
#:              InitialiseDatabase.sh [-h|--help]
#:              Parameters:
#:              None       Reads DATABASEINSTALLATIONTYPE, DATABASEDBaaSINSTALLATIONTYPE, and CLOUDHOST from config.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/CheckConfigValue.sh
#:              - ${HOME}/services/database/selfmanaged/<engine>/Initialise<Engine>DB.sh
#:              - ${HOME}/services/database/dbaas/<cloudhost>/<engine>/Initialise<Engine>DB.sh
#:              - External binaries: cat, echo, grep, cut, mkdir, touch
#:              Exit Codes:
#:              0          Database initialised cleanly and ${HOME}/runtime/DB_INITIALISED marker created
#:              1          Missing /home/homedir.dat, unsupported engine/provider, or driver failure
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
####################################################################################
set -e

# Resolve the server toolkit root directory from /home/homedir.dat
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

	export HOME
else
	"${ECHO}" "Application framework configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
initialise_maria_db_script="${HOME}/services/database/selfmanaged/mariadb/InitialiseMariaDB.sh"
initialise_my_sqldb_script="${HOME}/services/database/selfmanaged/mysql/InitialiseMySQLDB.sh"
initialise_postgres_db_script="${HOME}/services/database/selfmanaged/postgres/InitialisePostgresDB.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
config_checker="${check_config_value_script}"

set +e
CLOUDHOST="$("${config_extractor}" 'CLOUDHOST')"
set -e

db_script=""

# 1. Self-managed database engines
if [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:Maria')" = "1" ]
then
	db_script="${initialise_maria_db_script}"
elif [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:MySQL')" = "1" ]
then
	db_script="${initialise_my_sqldb_script}"
elif [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:Postgres')" = "1" ]
then
	db_script="${initialise_postgres_db_script}"
fi

# 2. Managed DBaaS engines (MariaDB / MySQL share the mysql DBaaS driver path)
if [ -z "${db_script}" ]
then
	dbaas_engine=""
	if [ "$("${config_checker}" 'DATABASEDBaaSINSTALLATIONTYPE:Maria')" = "1" ] || [ "$("${config_checker}" 'DATABASEDBaaSINSTALLATIONTYPE:MySQL')" = "1" ]
	then
		dbaas_engine="mysql"
		dbaas_script_name="InitialiseMySQLDB.sh"
	elif [ "$("${config_checker}" 'DATABASEDBaaSINSTALLATIONTYPE:Postgres')" = "1" ]
	then
		dbaas_engine="postgres"
		dbaas_script_name="InitialisePostgresDB.sh"
	fi

	if [ -n "${dbaas_engine}" ]
	then
		case "${CLOUDHOST}" in
			digitalocean|exoscale|linode|vultr)
				db_script="${HOME}/services/database/dbaas/${CLOUDHOST}/${dbaas_engine}/${dbaas_script_name}"
				;;
			*)
				"${ECHO}" "Error: Unsupported or missing CLOUDHOST '${CLOUDHOST}' for DBaaS engine '${dbaas_engine}'." >&2
				exit 1
				;;
		esac
	fi
fi

if [ -z "${db_script}" ]
then
	"${ECHO}" "Error: No valid self-managed or DBaaS database installation type configured." >&2
	exit 1
fi

if [ ! -x "${db_script}" ]
then
	"${ECHO}" "Error: Database initialisation driver missing or not executable at ${db_script}" >&2
	exit 1
fi

if ! "${db_script}"
then
	"${ECHO}" "Error: Database initialisation failed in ${db_script}" >&2
	exit 1
fi

if [ ! -d "${HOME}/runtime" ]
then
	"${MKDIR}" -p "${HOME}/runtime"
fi

"${TOUCH}" "${HOME}/runtime/DB_INITIALISED"
exit 0
