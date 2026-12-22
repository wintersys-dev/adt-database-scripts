#!/bin/sh
#: Name:        InitialisePostgresDB.sh
#: Purpose:     Initialises a self-managed PostgreSQL instance, creates application role/database, and configures pg_hba.conf.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialisePostgresDB.sh
#:              InitialisePostgresDB.sh [-h|--help]
###################################################################################
set -x
set -e

if [ -r /home/homedir.dat ]
then
        HOME="$(cat /home/homedir.dat)"
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

        if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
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

IP_MASK="$("${PRINTF:-printf}" '%s\n' "${IP_MASK}" | "${SED:-sed}" 's/%/0/g')"
DB_PORT="${DB_PORT:-5432}"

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
                IP_MASK="$("${PRINTF:-printf}" '%s' "${LOCAL_PRIV_IP}" | "${AWK:-awk}" -F. '{print $1"."$2".0.0"}')"
        fi
fi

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

if [ -f "${HOME}/runtime/restoration_archives/ARCHIVE_ID" ]
then
        archive_id="$(${CAT} "${HOME}/runtime/restoration_archives/ARCHIVE_ID" | ${SED} -e 's/\./_/g' -e 's/-/_/g' | "${TR}" -d '[:space:]')"
        base_db_n="$("${PRINTF:-printf}" '%s\n' "${DB_N}" | "${SED}" 's/_archive.*//g')"
        DB_N="${base_db_n}_${archive_id}"
fi
if [ "$("${config_checker}" 'DATABASEINSTALLATIONTYPE:Postgres')" = "1" ]
then
        set +e
        postgres_config="$(${FIND} /etc/postgresql -name pg_hba.conf -print 2>/dev/null | ${TAIL} -1)"
        [ -z "${postgres_config}" ] && [ -f "/usr/local/pgsql/data/pg_hba.conf" ] && postgres_config="/usr/local/pgsql/data/pg_hba.conf"
        [ -z "${postgres_config}" ] && postgres_config="$(${FIND} / -name pg_hba.conf -print 2>/dev/null | ${TAIL} -1)"

        postgres_sql_config="${postgres_config%/*}/postgresql.conf"
        if [ ! -f "${postgres_sql_config}" ]
        then
                postgres_sql_config="$(${FIND} /etc/postgresql -name postgresql.conf -print 2>/dev/null | ${TAIL} -1)"
        fi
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
                DB_N_original="$("${PRINTF:-printf}" '%s\n' "${DB_N}" | "${SED}" 's/_archive.*//g')"
        fi

        DB_N="$("${PRINTF:-printf}" '%s\n' "${DB_N}" | "${TR}" '[:upper:]' '[:lower:]')"
        DB_N_original="$("${PRINTF:-printf}" '%s\n' "${DB_N_original}" | "${TR}" '[:upper:]' '[:lower:]')"
        [ -z "${DB_N_original}" ] && DB_N_original="${DB_N}"

        init_psql="${init_dir}/initialiseDB.psql"

        escape_sed_rep()
        {
                "${PRINTF:-printf}" '%s' "${1}" | "${SED}" -e 's/[\\&|]/\\&/g'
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

        pg_data_dir="${postgres_config%/*}"
        if ! "${GREP:-grep}" -q "^[[:space:]]*ssl_cert_file" "${postgres_sql_config}" && [ ! -f "${pg_data_dir}/server.crt" ]
        then
                openssl req -new -x509 -days 3650 -nodes -text -out "${pg_data_dir}/server.crt" -keyout "${pg_data_dir}/server.key" -subj "/CN=postgres" >/dev/null 2>&1
                chown postgres:postgres "${pg_data_dir}/server.crt" "${pg_data_dir}/server.key"
                chmod 600 "${pg_data_dir}/server.key"
        fi

        "${SED}" -i "s/^[[:space:]]*#\?[[:space:]]*listen_addresses[[:space:]]*=.*/listen_addresses = '*'/" "${postgres_sql_config}"
        "${SED}" -i "/^port/c\        port = ${DB_PORT}" "${postgres_sql_config}"
        "${SED}" -i "/^#port/c\        port = ${DB_PORT}" "${postgres_sql_config}"
        "${SED}" -i "/^ssl /c\        ssl = on" "${postgres_sql_config}"
        "${SED}" -i "/^#ssl /c\        ssl = on" "${postgres_sql_config}"

        "${SED}" -i '1i host    all       postgres        127.0.0.1/32            trust #BOOTSTRAP' "${postgres_config}"

        "${service_runner}" postgresql restart

        TRIES=0
        while [ "${TRIES}" -lt 10 ]
        do
                /usr/bin/pg_isready -h 127.0.0.1 -p "${DB_PORT}" >/dev/null 2>&1 && break
                TRIES=$(( TRIES + 1 ))
                sleep 1
        done

        set +e
        "${SUDO}" -u postgres "${PSQL}" -h 127.0.0.1 -p "${DB_PORT}" template1 < "${init_psql}"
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
                        "${SED}" -i "/#BOOTSTRAP/d" "${postgres_config}"
                        "${ECHO}" "Error: Failed to set postgres user to NOLOGIN (exit code ${psql_exit})." >&2
                        exit 1
                else
                        "${SED}" -i "/#BOOTSTRAP/d" "${postgres_config}"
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

        TRIES=0
        while [ "${TRIES}" -lt 10 ]
        do
                /usr/bin/pg_isready -h 127.0.0.1 -p "${DB_PORT}" >/dev/null 2>&1 && break
                TRIES=$(( TRIES + 1 ))
                sleep 1
        done
fi

exit 0


