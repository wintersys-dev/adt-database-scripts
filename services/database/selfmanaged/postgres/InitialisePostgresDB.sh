#!/bin/sh
#: Name:        InitialisePostgresDB.sh
#: Purpose:     Initialises a self-managed PostgreSQL instance, creates application role/database, and configures pg_hba.conf.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialisePostgresDB.sh
#:              InitialisePostgresDB.sh [-h|--help]
#:              Parameters:
#:              None       Reads DBUSERNAME, DBPASSWORD, DBNAME, IPMASK, and DBPORT from configuration.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/CheckConfigValue.sh
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - ${HOME}/services/database/selfmanaged/postgres/live/postgres.psql
#:              - /usr/bin/psql
#:              - External binaries: cat, echo, grep, cut, mkdir, cp, rm, sed, tr, find, tail, sort, uniq, sudo
#:              Exit Codes:
#:              0          Self-managed PostgreSQL instance initialised and restarted cleanly
#:              1          Missing /home/homedir.dat, missing DB parameters/configs, or SQL/service failure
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
set -x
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
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
        "${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
        exit 1
fi

config_extractor="${extract_config_value_script}"
config_checker="${check_config_value_script}"
service_runner="${run_service_command_script}"

set +e
IP_MASK="$("${config_extractor}" 'IPMASK')"
DB_PORT="$("${config_extractor}" 'DBPORT')"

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

IP_MASK="$("${PRINTF}" '%s\n' "${IP_MASK}" | "${SED}" 's/%/0/g')"
DB_PORT="${DB_PORT:-5432}"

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

if [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:Postgres')" = "1" ]
then
        set +e
        postgres_config="$(${FIND} /etc/postgresql -name pg_hba.conf -print 2>/dev/null | ${TAIL} -1)"
        [ -z "${postgres_config}" ] && postgres_config="$(${FIND} / -name pg_hba.conf -print 2>/dev/null | ${TAIL} -1)"

        postgres_sql_config="$(${FIND} /etc/postgresql -name postgresql.conf -print 2>/dev/null | ${TAIL} -1)"
        [ -z "${postgres_sql_config}" ] && postgres_sql_config="$(${FIND} / -name postgresql.conf -print 2>/dev/null | ${GREP} etc | ${TAIL} -1)"
        set -e

        if [ -z "${postgres_config}" ] || [ ! -f "${postgres_config}" ] || [ -z "${postgres_sql_config}" ] || [ ! -f "${postgres_sql_config}" ]
        then
                "${ECHO}" "Error: Could not locate PostgreSQL configuration files (pg_hba.conf / postgresql.conf)." >&2
                exit 1
        fi

        psql_tmpl="${HOME}/services/database/selfmanaged/postgres/live/postgres.psql"
        if [ ! -r "${psql_tmpl}" ]
        then
                "${ECHO}" "Error: PostgreSQL initialization template missing at ${psql_tmpl}" >&2
                exit 1
        fi

        init_dir="${HOME}/runtime/postgres-init"
        if [ ! -d "${init_dir}" ]
        then
                "${MKDIR}" -p "${init_dir}"
        fi

        if "${GREP}" -q '_archive' "${postgres_config}"
        then
                DB_N_original="$(${GREP} -o ' [^ ]*archive[^ ]* ' "${postgres_config}" | "${AWK}" '{print $1}' | "${SORT}" -u | "${TAIL}" -1)"
        else
                DB_N_original="$("${PRINTF}" '%s\n' "${DB_N}" | "${SED}" 's/_archive.*//g')"
        fi

        DB_N="$("${PRINTF}" '%s\n' "${DB_N}" | "${TR}" '[:upper:]' '[:lower:]')"
        DB_N_original="$("${PRINTF}" '%s\n' "${DB_N_original}" | "${TR}" '[:upper:]' '[:lower:]')"
        [ -z "${DB_N_original}" ] && DB_N_original="${DB_N}"

        init_psql="${init_dir}/initialiseDB.psql"

        escape_sed_rep()
        {
                "${PRINTF}" '%s' "${1}" | "${SED}" -e 's/[\\&|]/\\&/g'
        }

escaped_db_n="$(escape_sed_rep "${DB_N}")"
escaped_db_u="$(escape_sed_rep "${DB_U}")"
escaped_db_p="$(escape_sed_rep "${DB_P}")"
escaped_ip_mask="$(escape_sed_rep "${IP_MASK}")"

(
        umask 077
        "${CP}" "${psql_tmpl}" "${init_psql}"
)


"${SED}" -i "s|XXXXDB_NXXXX|${escaped_db_n}|g" "${init_psql}"
"${SED}" -i "s|XXXXDB_UXXXX|${escaped_db_u}|g" "${init_psql}"
"${SED}" -i "s|XXXXDB_PXXXX|${escaped_db_p}|g" "${init_psql}"
"${SED}" -i "s|XXXXIP_MASKXXXX|${escaped_ip_mask}|g" "${init_psql}"

"${SED}" -i "/listen_addresses/c\        listen_addresses = '*'" "${postgres_sql_config}"
"${SED}" -i "/^port/c\        port = ${DB_PORT}" "${postgres_sql_config}"
"${SED}" -i "/^#port/c\        port = ${DB_PORT}" "${postgres_sql_config}"
"${SED}" -i "/^ssl /c\        ssl = on" "${postgres_sql_config}"
"${SED}" -i "/^#ssl /c\        ssl = on" "${postgres_sql_config}"

"${SED}" -i '1i host    all       postgres        127.0.0.1/32            trust #BOOTSTRAP' "${postgres_config}"


"${service_runner}" postgresql restart

set +e
/usr/bin/sudo -u postgres "${PSQL}" -h 127.0.0.1  -p "${DB_PORT}" template1 < "${init_psql}"
psql_exit="$?"
set -e

if [ "${psql_exit}" -ne 0 ]
then
        "${ECHO}" "Error: Failed to execute PostgreSQL initialization script (exit code ${psql_exit})." >&2
        exit 1
else 
        set +e
        /usr/bin/sudo -u postgres "${PSQL}" -h 127.0.0.1 -p "${DB_PORT}" template1 -c "ALTER USER postgres NOLOGIN;"
        psql_exit="$?"
        set -e

        if [ "${psql_exit}" -ne 0 ]
        then
                "${SED}" -i "/#BOOTSTRAP/d" ${postgres_config}
                "${ECHO}" "Error: Failed to set postgres user to NOLOGIN (exit code ${psql_exit})." >&2
                exit 1
        else 
                "${SED}" -i "/#BOOTSTRAP/d" ${postgres_config}
        fi
fi

if [ "${DB_N_original}" = "${DB_N}" ]
then
        "${SED}" -i '/128/d' "${postgres_config}"
        "${SED}" -i '/template1/d' "${postgres_config}"
        "${SED}" -i "/${escaped_db_n}/d" "${postgres_config}"
        {
                "${ECHO}" "hostssl       template1            ${DB_U}          127.0.0.1/32          scram-sha-256"
                "${ECHO}" "hostssl       template1            ${DB_U}          ${IP_MASK}/16         scram-sha-256"
                "${ECHO}" "hostssl       ${DB_N}              ${DB_U}          127.0.0.1/32          scram-sha-256"
                "${ECHO}" "hostssl       ${DB_N}              ${DB_U}          ${IP_MASK}/16         scram-sha-256"
                "${ECHO}" "host          ${DB_N}              ${DB_U}_notls    ${IP_MASK}/16         scram-sha-256"
                "${ECHO}" "hostssl       adt_ops              ${DB_U}          127.0.0.1/32          scram-sha-256"
                "${ECHO}" "hostssl       adt_ops              ${DB_U}          ${IP_MASK}/16         scram-sha-256"

        } >> "${postgres_config}"
else
        "${SED}" -i "s|${DB_N_original}|${escaped_db_n}|g" "${postgres_config}"
fi

"${service_runner}" postgresql restart
fi

exit 0
