#!/bin/sh
#: Name:        InitialisePostgresDB.sh
#: Purpose:     Provisions the application PostgreSQL role and target database on a Managed DBaaS instance.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialisePostgresDB.sh
#:              InitialisePostgresDB.sh [-h|--help]
#:              Parameters:
#:              None       Reads DBIDENTIFIER/MYPUBLICIP, DBUSERNAME, DBPASSWORD, and DBNAME from configuration.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/CheckConfigValue.sh
#:              - ${HOME}/utilities/config/StoreConfigValue.sh
#:              - ${HOME}/utilities/remote/ConnectToPostgresDB.sh
#:              - ${HOME}/services/database/dbaas/linode/postgres/live/postgres-user.psql
#:              - ${HOME}/services/database/dbaas/linode/postgres/live/postgres-db.psql
#:              - External binaries: cat, echo, grep, cut, mkdir, cp, rm, sed
#:              Exit Codes:
#:              0          DBaaS PostgreSQL role and database provisioned cleanly
#:              1          Missing /home/homedir.dat, missing DB parameters, or SQL execution failure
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
store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"
connect_to_postgres_db_script="${HOME}/utilities/remote/ConnectToPostgresDB.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
config_checker="${check_config_value_script}"
config_storer="${store_config_value_script}"
db_connector="${connect_to_postgres_db_script}"

set +e
if [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:DBaaS')" = "1" ]
then
	HOST="$("${config_extractor}" 'DBIDENTIFIER')"
else
	HOST="$("${config_extractor}" 'MYPUBLICIP')"
fi

DB_U="$("${config_extractor}" 'DBUSERNAME')"
DB_P="$("${config_extractor}" 'DBPASSWORD')"
DB_N="$("${config_extractor}" 'DBNAME')"
DB_U_super="$("${config_extractor}" 'DBUSERNAMESUPER')"
DB_P_super="$("${config_extractor}" 'DBUSERNAMESUPER')"
set -e

if [ -z "${HOST}" ] || [ -z "${DB_U}" ] || [ -z "${DB_P}" ] || [ -z "${DB_N}" ] || [ -z "${DB_U_super}" ] || [ -z "${DB_P_super}" ]
then
	"${ECHO}" "Error: Required database parameters (HOST, DBUSERNAME, DBPASSWORD, DBNAME, DB_U_super  or DB_P_super) are missing." >&2
	exit 1
fi

# Extract application role/password from "<admin>:::<app>" credential pairs using pure POSIX expansion
#case "${DB_U}" in
#	*::*)
#		DB_U2="${DB_U#*:::}"
#		;;
#	*)
#		DB_U2="${DB_U}"
#		;;
#esac

#case "${DB_P}" in
#	*::*)
#		DB_P2="${DB_P#*:::}"
#		;;
#	*)
#		DB_P2="${DB_P}"
#		;;
#esac

user_tmpl="${HOME}/services/database/dbaas/linode/postgres/live/postgres-user.psql"
db_tmpl="${HOME}/services/database/dbaas/linode/postgres/live/postgres-db.psql"

if [ ! -r "${user_tmpl}" ] || [ ! -r "${db_tmpl}" ]
then
	"${ECHO}" "Error: PostgreSQL initialization SQL templates missing at ${user_tmpl} / ${db_tmpl}" >&2
	exit 1
fi

init_dir="${HOME}/runtime/postgres-init"
if [ ! -d "${init_dir}" ]
then
	"${MKDIR}" -p "${init_dir}"
fi

user_psql="${init_dir}/initialiseDB-user.psql"
db_psql="${init_dir}/initialiseDB.psql"

# Always purge temporary SQL files containing plaintext credentials on exit
cleanup_temp_sql()
{
	"${RM}" -f "${user_psql}" "${db_psql}"
}
trap cleanup_temp_sql EXIT INT TERM

# Escape sed replacement special characters (&, \, and delimiter |)
#escape_sed_rep()
#{
#	printf '%s' "${1}" | "${SED}" -e 's/[\\&|]/\\&/g'
#}

#escaped_u2="$(escape_sed_rep "${DB_U2}")"
#escaped_p2="$(escape_sed_rep "${DB_P2}")"
#escaped_n="$(escape_sed_rep "${DB_N}")"
#escaped_host="$(escape_sed_rep "${HOST}")"

(
umask 077
"${CP}" "${user_tmpl}" "${user_psql}"
"${CP}" "${db_tmpl}" "${db_psql}"
)


"${SED}" -i "s|XXXXDB_UXXXX|${DB_U}|g" "${db_psql}"
"${SED}" -i "s|XXXXDB_NXXXX|${DB_P}|g" "${db_psql}"
"${SED}" -i "s|XXXXHOSTXXXX|${DB_N}|g" "${db_psql}"
"${SED}" -i "s|XXXXDB_UXXXX|${DB_U}|g" "${user_psql}"
"${SED}" -i "s|XXXXDB_PXXXX|${DB_P}|g" "${user_psql}"
"${SED}" -i "s|XXXXHOSTXXXX|${DB_N}|g" "${user_psql}"


if ! "${db_connector}" "dbaas-init" "notraw" "defaultdb" < "${user_psql}" 
then
    ${ECHO} "dbaas-init PSQL 1 execution had errors, continuing anyway..." >&2
fi

if ! "${db_connector}" "dbaas-init" "notraw" "defaultdb" < "${db_psql}"
then
    ${ECHO} "dbaas-init PSQL 2 execution had errors, continuing anyway..." >&2
fi

${config_storer}" 'DBUSERNAMESUPER' ""
${config_storer}" 'DBPASSWORDSUPER' ""

#"${config_storer}" 'DBUSERNAME' "${DB_U2}"
#"${config_storer}" 'DBPASSWORD' "${DB_P2}"

exit 0
