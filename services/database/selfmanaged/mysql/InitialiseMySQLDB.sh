#!/bin/sh
#: Name:        InitialiseMySQLDB.sh
#: Purpose:     Initialises a self-managed MySQL instance, creates application user/database, and applies server config.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialiseMySQLDB.sh
#:              InitialiseMySQLDB.sh [-h|--help]
#:              Parameters:
#:              None       Reads DBUSERNAME, DBPASSWORD, DBNAME, IPMASK, DBPORT, and SERVERUSERPASSWORD from configuration.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - ${HOME}/services/database/selfmanaged/mysql/live/mysql.sql
#:              - ${HOME}/services/database/selfmanaged/mysql/live/mysql.config
#:              - /usr/bin/mysql
#:              - External binaries: cat, echo, grep, cut, mkdir, cp, rm, sed, tr, id, sudo
#:              Exit Codes:
#:              0          Self-managed MySQL instance initialised and restarted cleanly
#:              1          Missing /home/homedir.dat, missing DB parameters/templates, or SQL/service failure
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
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
service_runner="${run_service_command_script}"

set +e
IP_MASK="$("${config_extractor}" 'IPMASK')"
DB_PORT="$("${config_extractor}" 'DBPORT')"
SERVER_USER_PASSWORD="$("${config_extractor}" 'SERVERUSERPASSWORD')"
set -e

if [ -z "${IP_MASK}" ]
then
        LOCAL_PRIV_IP="$(
                ip -4 addr show scope global 2>/dev/null \
                        | "${AWK:-awk}" '/inet / {
                                sub(/\/.*/, "", $2)
                                if ($2 ~ /^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.|198\.1[89]\.)/) {
                                        print $2
                                        exit
                                }
                        }'
        )"
        if [ -n "${LOCAL_PRIV_IP}" ]
        then
                IP_MASK="$("${PRINTF:-printf}" '%s' "${LOCAL_PRIV_IP}" | "${AWK:-awk}" -F. '{print $1"."$2".%.%"}')"
        fi
fi

if [ -f /tmp/original_credentials.dat ]
then
	DB_U="$(${GREP} '^DATABASE_USERNAME:' /tmp/original_credentials.dat | "${CUT}" -d':' -f2-)"
	DB_P="$(${GREP} '^DATABASE_PASSWORD:' /tmp/original_credentials.dat | "${CUT}" -d':' -f2-)"
	DB_N="$(${GREP} '^DATABASE_NAME:' /tmp/original_credentials.dat | "${CUT}" -d':' -f2-)"
	"${RM}" -f /tmp/original_credentials.dat
else
	DB_U="$("${config_extractor}" 'DBUSERNAME')"
	DB_P="$("${config_extractor}" 'DBPASSWORD')"
	DB_N="$("${config_extractor}" 'DBNAME')"
fi
set -e

# Strip any leading "<prefix>:::" qualifier if present
case "${DB_U}" in
	*::*)
		DB_U="${DB_U#*:::}"
		;;
esac

case "${DB_P}" in
	*::*)
		DB_P="${DB_P#*:::}"
		;;
esac

if [ -z "${DB_U}" ] || [ -z "${DB_P}" ] || [ -z "${DB_N}" ]
then
	"${ECHO}" "Error: Required database parameters (DBUSERNAME, DBPASSWORD, or DBNAME) are missing." >&2
	exit 1
fi

# Append archive ID suffix when initialising a restoration database
if [ -f "${HOME}/runtime/restoration_archives/ARCHIVE_ID" ]
then
	archive_id="$(${CAT} "${HOME}/runtime/restoration_archives/ARCHIVE_ID" | ${SED} -e 's/\./_/g' -e 's/-/_/g' | "${TR}" -d '[:space:]')"
	base_db_n="$("${PRINTF}" '%s\n' "${DB_N}" | "${SED}" 's/_archive.*//g')"
	DB_N="${base_db_n}_${archive_id}"
fi

sql_tmpl="${HOME}/services/database/selfmanaged/mysql/live/mysql.sql"

if [ ! -r "${sql_tmpl}" ] 
then
	"${ECHO}" "Error: MySQL initialization template files missing under ${HOME}/services/database/selfmanaged/mysql/live/" >&2
	exit 1
fi

init_dir="${HOME}/runtime/mysql-init"
if [ ! -d "${init_dir}" ]
then
	"${MKDIR}" -p "${init_dir}"
fi

init_sql="${init_dir}/initialiseDB.sql"
credentials_file="${HOME}/.mysql-credentials-$$.cnf"

# Always purge temporary SQL and credential files containing plaintext passwords on exit
cleanup_sensitive_files()
{
	"${RM}" -f "${init_sql}" "${credentials_file}"
}
trap cleanup_sensitive_files EXIT INT TERM

# Escape sed replacement special characters (&, \, and delimiter |)
escape_sed_rep()
{
	printf '%s' "${1}" | "${SED}" -e 's/[\\&|]/\\&/g'
}

escaped_db_n="$(escape_sed_rep "${DB_N}")"
escaped_db_u="$(escape_sed_rep "${DB_U}")"
escaped_db_p="$(escape_sed_rep "${DB_P}")"
escaped_ip_mask="$(escape_sed_rep "${IP_MASK}")"
escaped_db_port="$(escape_sed_rep "${DB_PORT:-3306}")"

(
umask 077
"${CP}" "${sql_tmpl}" "${init_sql}"
{
	"${ECHO}" "[client]"
	"${ECHO}" "password=${DB_P}"
	} > "${credentials_file}"
	)

	"${SED}" -i "s|XXXXDB_NXXXX|${escaped_db_n}|g" "${init_sql}"
	"${SED}" -i "s|XXXXDB_UXXXX|${escaped_db_u}|g" "${init_sql}"
	"${SED}" -i "s|XXXXDB_PXXXX|${escaped_db_p}|g" "${init_sql}"
	"${SED}" -i "s|XXXXIP_MASKXXXX|${escaped_ip_mask}|g" "${init_sql}"

	"${service_runner}" mysql start

	# Attempt local auth_socket root auth first, then passworded root, then application user
	set +e
	"${MYSQL}" -A -u root < "${init_sql}" >/dev/null 2>&1
	init_exit="$?"

	if [ "${init_exit}" -ne 0 ]
	then
		"${MYSQL}" --defaults-extra-file="${credentials_file}" -A -u root < "${init_sql}" >/dev/null 2>&1
		init_exit="$?"
	fi

	if [ "${init_exit}" -ne 0 ]
	then
		"${MYSQL}" --defaults-extra-file="${credentials_file}" -A -u "${DB_U}" < "${init_sql}"
		init_exit="$?"
	fi
	set -e

	if [ "${init_exit}" -ne 0 ]
	then
		"${ECHO}" "Error: Failed to execute MySQL initialization SQL script (exit code ${init_exit})." >&2
		exit 1
	fi

	if [ -f /etc/mysql/my.cnf ] && [ -n "${DB_PORT}" ]
	then
		if [ "$(${ID} -u)" -eq 0 ]
		then
			"${SED}" -i "s|^[[:space:]]*port[[:space:]]*=.*|port = ${DB_PORT}|g" /etc/mysql/my.cnf
		else
			printf '%s\n' "${SERVER_USER_PASSWORD}" | "${SUDO}" -S "${SED}" -i "s|^[[:space:]]*port[[:space:]]*=.*|port = ${DB_PORT}|g" /etc/mysql/my.cnf
		fi
	fi

	"${service_runner}" mysql restart

	exit 0
