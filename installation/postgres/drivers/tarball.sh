#!/bin/sh
#: Name:        tarball.sh
#: Purpose:     Modular Percona binary tarball driver for installing and configuring
#:              PostgreSQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Requires:    wget ca-certificates openssl libreadline8t64 libicu-dev libssl3t64 zlib1g libxml2 libxslt1.1 libldap2 libpam0g
#:
#: Usage:       . "${HOME}/installation/postgres/drivers/tarball.sh"
###################################################################################
set -eu

if [ -r /home/homedir.dat ]
then
        HOME="$("${CAT:-cat}" /home/homedir.dat)"
        if [ -r "${HOME}/utilities/config/Environment.sh" ]
        then
                . "${HOME}/utilities/config/Environment.sh"
        fi
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
        "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
        exit 0
fi

OPENSSL="${OPENSSL:-$(command -v openssl 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/openssl')}"
UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
GROUPADD="${GROUPADD:-$(command -v groupadd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/groupadd')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
SU="${SU:-$(command -v su 2>/dev/null || "${PRINTF:-printf}" '/bin/su')}"

DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/postgres/drivers}"
INSTALL_DIR="/opt/pgdistro"
DATA_DIR="/usr/local/pgsql/data"
PG_USER="postgres"
SERVICE_NAME="percona-postgresql"

PERCONA_SCHEME="https"
TARBALL_PAGE_BASE="$("${PRINTF:-printf}" "%s://%s.%s.%s/postgresql" "${PERCONA_SCHEME}" "docs" "percona" "com")"

RESOLVED_PG_MAJOR=""
PG_BIN=""
PSQL_BIN=""
PG_ISREADY_BIN=""
TARBALL_FILE=""

driver_check_dependencies() {
        for CMD in "${WGET:-wget}" "${OPENSSL}" "${UNAME}" "${USERADD}" "${GROUPADD}" "${GETENT}" "${SU}" "${TAR:-tar}" "${GZIP:-gzip}" "${TR:-tr}" "${HEAD:-head}" "${BASENAME:-basename}" "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${SHA256SUM:-sha256sum}" "${SYSTEMCTL:-systemctl}"
        do
                command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
        done

        RESOLVED_PG_MAJOR="18"
        if [ -n "${PG_VERSION:-}" ]
        then
                RESOLVED_PG_MAJOR="$("${PRINTF:-printf}" '%s' "${PG_VERSION}" | "${CUT:-cut}" -d. -f1)"
        fi

        SERVICE_NAME="percona-postgresql"
        PG_BIN="${INSTALL_DIR}/percona-postgresql${RESOLVED_PG_MAJOR}/bin"
        PSQL_BIN="${PG_BIN}/psql"
        PG_ISREADY_BIN="${PG_BIN}/pg_isready"
}

driver_check_existing() {
        if [ -x "${PG_BIN}/postgres" ] || [ -x "${PSQL_BIN}" ]
        then
                die "Percona PostgreSQL ${RESOLVED_PG_MAJOR} is already installed in ${INSTALL_DIR}"
        fi
}

driver_acquire_software() {
        WORK_DIR="${TMP:-/tmp}"

        if [ -n "${LOCAL_TARBALL_PATH:-}" ]
        then
                [ -f "${LOCAL_TARBALL_PATH}" ] || die "Specified tarball not found: ${LOCAL_TARBALL_PATH}"
                TARBALL_FILE="${LOCAL_TARBALL_PATH}"
                return 0
        fi

        ARCH="$("${UNAME}" -m)"
        case "${ARCH}" in
                x86_64|aarch64)
                        ;;
                *)
                        die "Unsupported architecture: ${ARCH}"
                        ;;
        esac

        SSL_RAW="$("${OPENSSL}" version | "${AWK:-awk}" '{print $2}')"
        case "${SSL_RAW}" in
                1.*)
                        SSL_TAG="ssl1.1"
                        ;;
                3.5.*)
                        SSL_TAG="ssl3.5"
                        ;;
                3.*)
                        SSL_TAG="ssl3"
                        ;;
                *)
                        die "Unsupported OpenSSL version: ${SSL_RAW}"
                        ;;
        esac

        TARBALL_PAGE="${TARBALL_PAGE_BASE}/${RESOLVED_PG_MAJOR}/tarball.html"
        log "Fetching latest Percona PostgreSQL ${RESOLVED_PG_MAJOR} tarball URL (${SSL_TAG}/${ARCH})"

        DOWNLOAD_URL="$(
                "${WGET:-wget}" -qO- "${TARBALL_PAGE}" \
                        | "${TR:-tr}" '"' '\n' \
                        | "${GREP:-grep}" -E "^${PERCONA_SCHEME}://downloads\.percona\.com/.*percona-postgresql-${RESOLVED_PG_MAJOR}\.[0-9]+-${SSL_TAG}-linux-${ARCH}\.tar\.gz$" \
                        | "${HEAD:-head}" -n 1
                )"

                [ -n "${DOWNLOAD_URL}" ] || die "Could not find matching tarball link for ${SSL_TAG} / ${ARCH}"

                TARBALL_NAME="$("${BASENAME:-basename}" "${DOWNLOAD_URL}")"
                TARBALL_FILE="${WORK_DIR}/${TARBALL_NAME}"
                SHA_URL="${DOWNLOAD_URL}.sha256"
                SHA_FILE="${WORK_DIR}/${TARBALL_NAME}.sha256"

                log "Downloading ${TARBALL_NAME} over HTTPS"
                "${WGET:-wget}" -q -O "${TARBALL_FILE}" "${DOWNLOAD_URL}" </dev/null || die "Failed to download Percona tarball"

                if "${WGET:-wget}" -q -O "${SHA_FILE}" "${SHA_URL}" </dev/null 2>/dev/null
                then
                        EXPECTED_SHA="$(
                                "${AWK:-awk}" '
                                /<html|<!DOCTYPE/ { exit }
                                {
                                        for (i = 1; i <= NF; i++) {
                                                if ($i ~ /^[0-9a-fA-F]{64}$/) {
                                                        print $i
                                                        exit
                                                }
                                }
                }
        ' "${SHA_FILE}"
        )"
        if [ -n "${EXPECTED_SHA}" ]
        then
                log "Verifying SHA-256 checksum"
                "${PRINTF:-printf}" '%s  %s\n' "${EXPECTED_SHA}" "${TARBALL_FILE}" | "${SHA256SUM:-sha256sum}" -c - || die "SHA-256 checksum mismatch for ${TARBALL_NAME}"
                                                fi
                                                fi

                                                "${GZIP:-gzip}" -t "${TARBALL_FILE}" >/dev/null 2>&1 || die "Downloaded file is not a valid gzip archive: ${TARBALL_NAME}"
                                        }
                                driver_install_software() {
                                        "${GETENT}" group "${PG_USER}" >/dev/null 2>&1 || "${GROUPADD}" --system "${PG_USER}"
                                        if ! "${ID:-id}" "${PG_USER}" >/dev/null 2>&1
                                        then
                                                log "Creating system user '${PG_USER}'"
                                                "${USERADD}" --system --gid "${PG_USER}" --home-dir "${DATA_DIR}" --shell /bin/sh "${PG_USER}" || die "Failed to create user ${PG_USER}"
                                                fi

                                                log "Extracting Percona binaries to ${INSTALL_DIR}"
                                                "${MKDIR:-mkdir}" -p "${INSTALL_DIR}"
                                                "${TAR:-tar}" -xzf "${TARBALL_FILE}" -C "${INSTALL_DIR}" || die "Failed to extract ${TARBALL_FILE}"
                                                "${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "${INSTALL_DIR}"
                                                for BIN in psql pg_dump pg_dumpall pg_restore pg_isready createdb dropdb createuser dropuser
                                                do
                                                        if [ -x "${PG_BIN}/${BIN}" ]
                                                        then
                                                                "${LN:-ln}" -sf "${PG_BIN}/${BIN}" "/usr/bin/${BIN}"
                                                fi
                                        done


                                        for MOD in percona-perl percona-python3 percona-tcl
                                        do
                                                if [ -d "${INSTALL_DIR}/${MOD}" ] && [ "${INSTALL_DIR}" != "/opt" ]
                                                then
                                                        "${RM:-rm}" -rf "/opt/${MOD}"
                                                        "${CP:-cp}" -r "${INSTALL_DIR}/${MOD}" /opt/
                                                fi
                                        done

                                        "${CAT:-cat}" <<EOF > /etc/profile.d/percona-pg.sh
                                        export PATH="${PG_BIN}:${INSTALL_DIR}/percona-pgbackrest/bin:${INSTALL_DIR}/percona-pgbouncer/bin:${INSTALL_DIR}/percona-patroni/bin:${INSTALL_DIR}/percona-pgpool-II/bin:${INSTALL_DIR}/percona-haproxy/sbin:${INSTALL_DIR}/percona-pgbadger:${INSTALL_DIR}/percona-etcd/bin:/opt/percona-perl/bin:/opt/percona-tcl/bin:/opt/percona-python3/bin:\$PATH"
                                        EOF
                                        "${CHMOD:-chmod}" 644 /etc/profile.d/percona-pg.sh

                                        if [ "${CLIENT_ONLY:-0}" -eq 1 ]
                                        then
                                                return 0
                                                fi

                                                log "Initializing PostgreSQL ${RESOLVED_PG_MAJOR} cluster in ${DATA_DIR}"
                                                "${MKDIR:-mkdir}" -p "${DATA_DIR}"
                                                "${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "${DATA_DIR}"
                                                "${CHMOD:-chmod}" 700 "${DATA_DIR}"

                                                if [ ! -f "${DATA_DIR}/PG_VERSION" ]
                                                then
                                                        "${SU}" - "${PG_USER}" -c "${PG_BIN}/initdb -D '${DATA_DIR}'" || die "Failed to initialize PostgreSQL cluster"
                                                fi
                                        }

                                driver_configure_backend() {
                                        [ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

                                        PG_CONF="${DATA_DIR}/postgresql.conf"
                                        PG_HBA="${DATA_DIR}/pg_hba.conf"

                                        [ -f "${PG_CONF}" ] || die "PostgreSQL configuration not found: ${PG_CONF}"

                                        "${SED:-sed}" -i "s/^#\?listen_addresses.*/listen_addresses = '${BIND_ADDRESS}'/" "${PG_CONF}"
                                        "${SED:-sed}" -i "s/^#\?port.*/port = ${PG_PORT}/" "${PG_CONF}"
                                        "${SED:-sed}" -i "s/^#\?password_encryption.*/password_encryption = scram-sha-256/" "${PG_CONF}"

                                        if [ -f "${PG_HBA}" ] && [ "${BIND_ADDRESS}" != "127.0.0.1" ]
                                        then
                                                if ! "${GREP:-grep}" -q '10\.0\.0\.0/8' "${PG_HBA}"
                                                then
                                                        "${PRINTF:-printf}" 'host    all             all             10.0.0.0/8              scram-sha-256\n' >> "${PG_HBA}"
                                                fi
                                                fi
                                        }


                                driver_register_services() {
                                        [ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

                                        log "Registering systemd service '${SERVICE_NAME}'"
                                        DOC_URL="${TARBALL_PAGE_BASE}/${RESOLVED_PG_MAJOR}/"

                                        "${CAT:-cat}" <<EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
                                        [Unit]
                                        Description=Percona Distribution for PostgreSQL ${RESOLVED_PG_MAJOR}
                                        Documentation=${DOC_URL}
                                        After=network-online.target
                                        Wants=network-online.target

                                        [Service]
                                        Type=simple
                                        User=${PG_USER}
                                        Group=${PG_USER}
                                        Environment=PGDATA=${DATA_DIR}
                                        ExecStart=${PG_BIN}/postgres -D \${PGDATA}
                                        ExecStartPost=/bin/sh -c 'for i in 1 2 3 4 5 6 7 8 9 10; do /usr/bin/pg_isready -h 127.0.0.1 -p ${PG_PORT} >/dev/null 2>&1 && exit 0; sleep 1; done; exit 1'
                                        ExecReload=/bin/kill -HUP \$MAINPID
                                        KillMode=mixed
                                        KillSignal=SIGINT
                                        TimeoutSec=infinity

                                        [Install]
                                        WantedBy=multi-user.target
                                        Alias=postgresql.service
EOF

                                        "${CHMOD:-chmod}" 644 "/etc/systemd/system/${SERVICE_NAME}.service"
                                }

