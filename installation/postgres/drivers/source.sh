#!/bin/sh
#: Name:        source.sh
#: Purpose:     Modular PostgreSQL source compilation driver for installing and configuring
#:              PostgreSQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Requires:    build-essential pkg-config wget ca-certificates libreadline-dev zlib1g-dev libssl-dev libicu-dev bison flex
#:
#: Usage:       . "${HOME}/installation/postgres/drivers/source.sh"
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

MAKE="${MAKE:-$(command -v make 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/make')}"
CC="${CC:-$(command -v gcc 2>/dev/null || command -v cc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/gcc')}"
NPROC="${NPROC:-$(command -v nproc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/nproc')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
GROUPADD="${GROUPADD:-$(command -v groupadd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/groupadd')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
SU="${SU:-$(command -v su 2>/dev/null || "${PRINTF:-printf}" '/bin/su')}"
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"

BASE="/opt/postgresql"
RELEASES="${BASE}/releases"
CURRENT="${BASE}/current"
DATA_DIR="/usr/local/pgsql/data"
PG_USER="postgres"
SERVICE_NAME="postgresql"
DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/postgres/drivers}"
PG_MANIFEST_FILE="${PG_MANIFEST_FILE:-${DRIVER_DIR}/postgresql_configure.manifest}"
INSTALL_DIR="/opt/postgres"

PG_SCHEME="https"
FTP_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "ftp" "postgresql" "org")"
DOCS_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "www" "postgresql" "org")"

RESOLVED_PG_MAJOR=""
RESOLVED_PG_FULL=""
RELEASE_DIR=""
PG_BIN=""
PSQL_BIN=""
PG_ISREADY_BIN=""
ARCHIVE=""
SRC_DIR=""
BUILD_JOBS="1"

driver_check_dependencies() {
        [ -r "${PG_MANIFEST_FILE}" ] || die "PostgreSQL configure manifest not found: ${PG_MANIFEST_FILE}"
        [ -n "${PG_VERSION:-}" ] || die "--version is required for --driver source (e.g. 17.4 or 18.1)"

        for CMD in "${WGET:-wget}" "${TAR:-tar}" "${SHA256SUM:-sha256sum}" "${MAKE}" "${CC}" "${NPROC}" "${USERADD}" "${GROUPADD}" "${GETENT}" "${SU}" "${LDCONFIG}" "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${LN:-ln}" "${SORT:-sort}" "${TAIL:-tail}"
        do
                command -v "${CMD}" >/dev/null 2>&1 || die "Missing build/system dependency: ${CMD}"
        done

        RESOLVED_PG_FULL="${PG_VERSION}"
        RESOLVED_PG_MAJOR="$("${PRINTF:-printf}" '%s' "${RESOLVED_PG_FULL}" | "${CUT:-cut}" -d. -f1)"

        PG_BIN="${INSTALL_DIR}/current/bin"
        PSQL_BIN="${PG_BIN}/psql"
        PG_ISREADY_BIN="${PG_BIN}/pg_isready"
        RELEASE_DIR="${RELEASES}/postgresql-${RESOLVED_PG_FULL}"

        CPU_COUNT="$("${NPROC}")"
        MEM_KB="$("${AWK:-awk}" '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '1048576')"
        MAX_RAM_JOBS=$(( MEM_KB / 524288 ))
        if [ "${MAX_RAM_JOBS}" -lt 1 ]
        then
                MAX_RAM_JOBS=1
        fi

        if [ "${CPU_COUNT}" -le "${MAX_RAM_JOBS}" ]
        then
                BUILD_JOBS="${CPU_COUNT}"
        else
                BUILD_JOBS="${MAX_RAM_JOBS}"
        fi
}

driver_check_existing() {
        if [ -e "${CURRENT}" ] || [ -L "${CURRENT}" ]
        then
                die "Existing installation: ${CURRENT}"
        fi
        if [ -d "${RELEASE_DIR}" ]
        then
                die "Existing release directory: ${RELEASE_DIR}"
        fi
}

driver_acquire_software() {
        WORK_DIR="${TMP:-/tmp}"
        PG_SCHEME="https"
        PG_FTP_HOST="$("${PRINTF:-printf}" '%s.%s.%s' 'ftp' 'postgresql' 'org')"
        PG_SOURCE_ROOT="${PG_SCHEME}://${PG_FTP_HOST}/pub/source"

        RESOLVED_PG_VERSION="${PG_VERSION:-18}"
        case "${RESOLVED_PG_VERSION}" in
                *.*)
                        ;;
                *)
                        MAJOR_VER="${RESOLVED_PG_VERSION}"
                        RESOLVED_PG_VERSION="$(
                                "${WGET:-wget}" -qO- "${PG_SOURCE_ROOT}/" \
                                        | "${GREP:-grep}" -oE "v${MAJOR_VER}\.[0-9]+/" \
                                        | "${TR:-tr}" -d 'v/' \
                                        | "${SORT:-sort}" -V \
                                        | "${TAIL:-tail}" -n 1
                        )"
                        [ -n "${RESOLVED_PG_VERSION}" ] || die "Could not resolve latest PostgreSQL ${MAJOR_VER}.x source release"
                        ;;
        esac

        ARCHIVE="postgresql-${RESOLVED_PG_VERSION}.tar.gz"
        BASE_URL="${PG_SOURCE_ROOT}/v${RESOLVED_PG_VERSION}"
        TARBALL_FILE="${WORK_DIR}/${ARCHIVE}"
        SHA_FILE="${WORK_DIR}/${ARCHIVE}.sha256"

        log "Downloading ${ARCHIVE} and SHA-256 manifest"
        "${WGET:-wget}" -q -O "${SHA_FILE}" "${BASE_URL}/${ARCHIVE}.sha256" </dev/null || die "Source checksum not found on mirror: ${BASE_URL}/${ARCHIVE}.sha256"
        EXPECTED_SHA="$("${AWK:-awk}" '{print $1; exit}' "${SHA_FILE}")"
        [ -n "${EXPECTED_SHA}" ] || die "Empty SHA-256 checksum for ${ARCHIVE}"

        "${WGET:-wget}" -q -O "${TARBALL_FILE}" "${BASE_URL}/${ARCHIVE}" </dev/null || die "Source archive not found on mirror: ${BASE_URL}/${ARCHIVE}"

        log "Verifying SHA-256 checksum"
        "${PRINTF:-printf}" '%s  %s\n' "${EXPECTED_SHA}" "${TARBALL_FILE}" | "${SHA256SUM:-sha256sum}" -c - || die "SHA-256 checksum mismatch for ${ARCHIVE}"
}


driver_install_software() {
        WORK_DIR="${TMP:-/tmp}"
        RESOLVED_PG_FULL="${RESOLVED_PG_VERSION}"
        BASE="${INSTALL_DIR}"
        RELEASES="${BASE}/releases"
        CURRENT="${BASE}/current"
        RELEASE_DIR="${RELEASES}/${RESOLVED_PG_FULL}"
        SRC_DIR="${WORK_DIR}/postgresql-${RESOLVED_PG_FULL}"
        BUILD_LOG="/var/tmp/postgresql-source-build.log"

        MEM_MB="$("${AWK:-awk}" '/MemTotal:/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '1024')"
        if [ "${MEM_MB}" -lt 1500 ]
        then
                BUILD_JOBS=1
        fi

        log "Extracting PostgreSQL ${RESOLVED_PG_FULL} source archive"
        TAR_OPTIONS="" "${TAR:-tar}" -xzf "${TARBALL_FILE}" -C "${WORK_DIR}" || die "Failed to extract ${TARBALL_FILE}"

        [ -d "${SRC_DIR}" ] || die "Extracted source directory not found: ${SRC_DIR}"

        "${MKDIR:-mkdir}" -p "${RELEASES}"

        MANIFEST_OPTS="$(
                "${SED:-sed}" -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "${PG_MANIFEST_FILE}" \
                        | "${GREP:-grep}" -v '^$' \
                        | "${TR:-tr}" '\n' ' '
        )"
        ALL_OPTS="--prefix=${RELEASE_DIR} ${MANIFEST_OPTS} ${PG_CONFIGURE_OPTS:-}"

        log "Configuring PostgreSQL ${RESOLVED_PG_FULL} using ${PG_MANIFEST_FILE} (jobs: ${BUILD_JOBS})"
        if ! (
                cd "${SRC_DIR}" || exit 1
                # Word splitting is intentional here for configure flag list
                # shellcheck disable=SC2086
                ./configure ${ALL_OPTS} >"${BUILD_LOG}" 2>&1 || exit 1

                "${PRINTF:-printf}" "Configure complete; compiling...\n"
                "${RM:-rm}" -f "${WORK_DIR}/.make_ok"
                ( "${MAKE}" -j"${BUILD_JOBS}" world-bin 2>&1 && touch "${WORK_DIR}/.make_ok" ) \
                        | "${TEE:-tee}" -a "${BUILD_LOG}" \
                        | "${AWK:-awk}" '
                                /Entering directory/ {
                                        dir = $0
                                        sub(/^.*\/src\//, "src/", dir)
                                        sub(/\x27.*$/, "", dir)
                                        if (dir ~ /^src\/(common|port|backend|bin\/[^\/]+|pl\/[^\/]+|interfaces\/libpq)$/ && !seen[dir]++) {
                                                printf "  -> Building %s\n", dir
                                                fflush()
                                        }
                                }
                        '

                [ -f "${WORK_DIR}/.make_ok" ] || exit 1

                "${PRINTF:-printf}" "Installing compiled binaries...\n"
                "${MAKE}" install-world-bin >>"${BUILD_LOG}" 2>&1 || exit 1
        )
        then
                "${TAIL:-tail}" -n 40 "${BUILD_LOG}" >&2 || true
                die "PostgreSQL source compilation failed"
        fi

        "${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"
        "${CHMOD:-chmod}" -R 755 "${BASE}" "${RELEASES}" "${RELEASE_DIR}"
        "${LN:-ln}" -sfn "${RELEASE_DIR}" "${CURRENT}"

        if [ -d "${CURRENT}/lib" ]
        then
                "${PRINTF:-printf}" '%s\n' "${CURRENT}/lib" > /etc/ld.so.conf.d/postgresql.conf
                "${LDCONFIG}"
        fi

        for BIN in psql pg_isready pg_dump pg_dumpall pg_restore createdb dropdb createuser dropuser
        do
                if [ -x "${CURRENT}/bin/${BIN}" ]
                then
                        "${RM:-rm}" -f "/usr/bin/${BIN}"
                        "${LN:-ln}" -sf "${CURRENT}/bin/${BIN}" "/usr/bin/${BIN}"
                fi
        done

        if [ "${CLIENT_ONLY:-0}" -eq 1 ]
        then
                return 0
        fi

        for SBIN in postgres pg_ctl initdb pg_basebackup pg_rewind
        do
                if [ -x "${CURRENT}/bin/${SBIN}" ]
                then
                        "${RM:-rm}" -f "/usr/sbin/${SBIN}"
                        "${LN:-ln}" -sf "${CURRENT}/bin/${SBIN}" "/usr/sbin/${SBIN}"
                fi
        done

        "${GETENT}" group "${PG_USER}" >/dev/null 2>&1 || "${GROUPADD}" --system "${PG_USER}"
        if ! "${ID:-id}" "${PG_USER}" >/dev/null 2>&1
        then
                "${USERADD}" --system --gid "${PG_USER}" --home-dir "${DATA_DIR}" --shell /bin/sh "${PG_USER}" || die "Failed to create system user ${PG_USER}"
        fi

        log "Initializing PostgreSQL ${RESOLVED_PG_FULL} cluster in ${DATA_DIR}"
        "${MKDIR:-mkdir}" -p "${DATA_DIR}"
        "${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "${DATA_DIR}"
        "${CHMOD:-chmod}" 700 "${DATA_DIR}"

        if [ ! -f "${DATA_DIR}/PG_VERSION" ]
        then
                "${SU}" - "${PG_USER}" -c "${CURRENT}/bin/initdb -D '${DATA_DIR}'" || die "Failed to initialize PostgreSQL cluster"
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
        DOC_URL="$("${PRINTF:-printf}" "%s://%s/docs/%s/" "${PG_SCHEME}" "${DOCS_HOST}" "${RESOLVED_PG_MAJOR}")"

        "${CAT:-cat}" <<EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
[Unit]
Description=PostgreSQL ${RESOLVED_PG_FULL} (Source Build)
Documentation=${DOC_URL}
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${PG_USER}
Group=${PG_USER}
Environment=PGDATA=${DATA_DIR}
ExecStart=${CURRENT}/bin/postgres -D \${PGDATA}
ExecReload=/bin/kill -HUP \$MAINPID
KillMode=mixed
KillSignal=SIGINT
TimeoutSec=infinity

[Install]
WantedBy=multi-user.target
EOF

        "${CHMOD:-chmod}" 644 "/etc/systemd/system/${SERVICE_NAME}.service"
}



