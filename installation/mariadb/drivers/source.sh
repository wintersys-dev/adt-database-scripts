#!/bin/sh
#: Name:        source.sh
#: Purpose:     Modular MariaDB source compilation driver for installing and configuring
#:              MariaDB in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        21/12/2026
#: Version:     1.0
#: Requires:    build-essential cmake pkg-config wget ca-certificates libssl-dev zlib1g-dev libsystemd-dev libncurses-dev libpcre2-dev bison flex python3 liblz4-dev liburing-dev libaio-dev
#:
#: Usage:       . "${HOME}/installation/mariadb/drivers/source.sh"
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

CMAKE="${CMAKE:-$(command -v cmake 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/cmake')}"
MAKE="${MAKE:-$(command -v make 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/make')}"
CXX="${CXX:-$(command -v g++ 2>/dev/null || command -v c++ 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/g++')}"
NPROC="${NPROC:-$(command -v nproc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/nproc')}"
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"
PIGZ="${PIGZ:-$(command -v pigz 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/pigz')}"

BASE="/opt/mariadb"
RELEASES="${BASE}/releases"
CURRENT="${BASE}/current"
MARIADB_BIN="${MARIADB:-/usr/bin/mariadb}"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"
DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mariadb/drivers}"
MARIADB_MANIFEST_FILE="${MARIADB_MANIFEST_FILE:-${DRIVER_DIR}/mariadb_cmake.manifest}"

MARIADB_SCHEME="https"
ARCHIVE_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "archive" "mariadb" "org")"

RELEASE_NAME=""
RELEASE_DIR=""
ARCHIVE=""
URL=""
BUILD_JOBS="1"

driver_check_dependencies() {
        [ -r "${MARIADB_MANIFEST_FILE}" ] || die "MariaDB CMake manifest not found: ${MARIADB_MANIFEST_FILE}"
        [ -n "${MARIADB_VERSION:-}" ] || die "--version is required for --driver source (e.g. 11.8.10)"

        for CMD in "${WGET:-wget}" "${TAR:-tar}" "${SHA256SUM:-sha256sum}" "${CMAKE}" "${MAKE}" "${CXX}" "${NPROC}" "${LDCONFIG}" "${GZIP:-gzip}" "${AWK:-awk}" "${SED:-sed}" "${TR:-tr}" "${TAIL:-tail}" "${TEE:-tee}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"
        do
                command -v "${CMD}" >/dev/null 2>&1 || die "Missing build/system dependency: ${CMD}"
        done

        RELEASE_NAME="mariadb-${MARIADB_VERSION}"
        RELEASE_DIR="${RELEASES}/${RELEASE_NAME}"
        ARCHIVE="${RELEASE_NAME}.tar.gz"
        URL="$("${PRINTF:-printf}" "%s://%s/mariadb-%s/source" "${MARIADB_SCHEME}" "${ARCHIVE_HOST}" "${MARIADB_VERSION}")"

        CPU_COUNT="$("${NPROC}")"
        MEM_KB="$("${AWK:-awk}" '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '2097152')"
        MAX_RAM_JOBS=$(( MEM_KB / 1572864 ))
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
        if [ "${CLIENT_ONLY:-0}" -eq 0 ] && [ -e "${UNIT}" ]
        then
                die "Existing service: ${UNIT}"
        fi
}

driver_acquire_software() {
        WORK_DIR="${TMP:-/tmp}"

        if [ -n "${LOCAL_TARBALL_PATH:-}" ]
        then
                [ -f "${LOCAL_TARBALL_PATH}" ] || die "Specified source tarball not found: ${LOCAL_TARBALL_PATH}"
                "${CP:-cp}" "${LOCAL_TARBALL_PATH}" "${WORK_DIR}/${ARCHIVE}"
                return 0
        fi

        log "Downloading ${ARCHIVE} and sha256sums.txt"
        "${WGET:-wget}" --spider -q "${URL}/${ARCHIVE}" || die "Source archive not found on mirror: ${URL}/${ARCHIVE}"
        "${WGET:-wget}" -q -O "${WORK_DIR}/sha256sums.txt" "${URL}/sha256sums.txt" || die "Failed to download sha256sums.txt"

        EXPECTED_SHA="$("${AWK:-awk}" -v f="${ARCHIVE}" '{n=$2; sub(/^\*/,"",n); sub(/^.*\//,"",n); if(n==f){print $1; exit}}' "${WORK_DIR}/sha256sums.txt")"
        [ -n "${EXPECTED_SHA}" ] || die "SHA-256 checksum not found for ${ARCHIVE}"

        "${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}" "${URL}/${ARCHIVE}" || die "Download failed: ${ARCHIVE}"
        "${PRINTF:-printf}" '%s  %s\n' "${EXPECTED_SHA}" "${WORK_DIR}/${ARCHIVE}" | "${SHA256SUM:-sha256sum}" -c - || die "SHA-256 verification failed"
}
driver_install_software() {
        WORK_DIR="${TMP:-/tmp}"
        SRC_DIR="${WORK_DIR}/${RELEASE_NAME}"
        BUILD_DIR="${WORK_DIR}/${RELEASE_NAME}-build"
        BUILD_LOG="${WORK_DIR}/cmake-build.log"

        DECOMPRESS_BIN="${GZIP:-gzip}"
        if command -v "${PIGZ}" >/dev/null 2>&1
        then
                DECOMPRESS_BIN="${PIGZ}"
        fi

        log "Extracting ${ARCHIVE}"
        TAR_OPTIONS="" "${DECOMPRESS_BIN}" -dc "${WORK_DIR}/${ARCHIVE}" | TAR_OPTIONS="" /usr/bin/tar -xf - -C "${WORK_DIR}" || die "Failed to extract ${ARCHIVE}"

        [ -d "${SRC_DIR}" ] || die "Extracted source directory not found: ${SRC_DIR}"

        if [ -f "${SRC_DIR}/scripts/sys_schema/CMakeLists.txt" ]
        then
                "${SED:-sed}" -i \
                        -e '/views\/i_s\/innodb_lock_waits\.sql/d' \
                        -e '/views\/i_s\/x_innodb_lock_waits\.sql/d' \
                        -e '/views\/p_s\/schema_table_lock_waits\.sql/d' \
                        -e '/views\/p_s\/x_schema_table_lock_waits\.sql/d' \
                        "${SRC_DIR}/scripts/sys_schema/CMakeLists.txt"
        fi

        "${MKDIR:-mkdir}" -p "${RELEASES}" "${BUILD_DIR}"

        MANIFEST_OPTS="$(
                "${TR:-tr}" -d '\r' < "${MARIADB_MANIFEST_FILE}" \
                        | "${SED:-sed}" -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
                        | "${GREP:-grep}" -v '^$' \
                        | "${TR:-tr}" '\n' ' '
        )"

        PATH_ARGS="-Wno-dev -DCMAKE_INSTALL_PREFIX=${RELEASE_DIR} -DMYSQL_DATADIR=${DATADIR} -DMYSQL_UNIX_ADDR=/run/mysqld/mysqld.sock -DSYSCONFDIR=/etc/mysql"
        CMAKE_ARGS="${PATH_ARGS} ${MANIFEST_OPTS}"

        if [ "${CLIENT_ONLY:-0}" -eq 1 ]
        then
                CMAKE_ARGS="${CMAKE_ARGS} -DWITHOUT_SERVER=ON"
        fi
        ALL_CMAKE_ARGS="${CMAKE_ARGS} ${MARIADB_CMAKE_OPTS:-}"

        log "Configuring and compiling MariaDB ${MARIADB_VERSION} using ${MARIADB_MANIFEST_FILE} (jobs: ${BUILD_JOBS})"
        if ! (
                cd "${BUILD_DIR}" || exit 1
                # Word splitting is intentional here for CMake flag list
                # shellcheck disable=SC2086
                "${CMAKE}" "${SRC_DIR}" ${ALL_CMAKE_ARGS} >"${BUILD_LOG}" 2>&1 || exit 1

                "${PRINTF:-printf}" "CMake configuration complete; compiling...\n"
                "${MAKE}" -j"${BUILD_JOBS}" 2>&1 \
                        | "${TEE:-tee}" -a "${BUILD_LOG}" \
                        | "${AWK:-awk}" '
                                /^\[[ 0-9]+%\]/ {
                                        pct = $0
                                        sub(/^\[[ ]*/, "", pct)
                                        sub(/%\].*$/, "", pct)
                                        pct += 0
                                        if (pct >= last + 5 || pct == 100) {
                                                print $0
                                                fflush()
                                                last = pct
                                        }
                                }
                        '

                "${GREP:-grep}" -q '^\[100%\]' "${BUILD_LOG}" || exit 1

                "${PRINTF:-printf}" "Installing compiled binaries...\n"
                "${MAKE}" install >>"${BUILD_LOG}" 2>&1 || exit 1
        )
        then
                "${GREP:-grep}" -n -C 8 "CMake Error" "${BUILD_LOG}" >&2 || "${TAIL:-tail}" -n 40 "${BUILD_LOG}" >&2 || true
                die "MariaDB source compilation failed"
        fi

        "${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"
        "${CHMOD:-chmod}" -R 755 "${BASE}" "${RELEASES}" "${RELEASE_DIR}"
        "${LN:-ln}" -sfn "${RELEASE_DIR}" "${CURRENT}"

        if [ -d "${CURRENT}/lib" ]
        then
                "${PRINTF:-printf}" '%s\n' "${CURRENT}/lib" > /etc/ld.so.conf.d/mariadb.conf
                "${LDCONFIG}"
        fi

        "${LN:-ln}" -sf "${CURRENT}/bin/mariadb" /usr/bin/mariadb
        "${LN:-ln}" -sf /usr/bin/mariadb /usr/bin/mysql
        "${LN:-ln}" -sf "${CURRENT}/bin/mariadb-admin" /usr/bin/mariadb-admin
        "${LN:-ln}" -sf "${CURRENT}/bin/mariadb-dump" /usr/bin/mariadb-dump
        "${LN:-ln}" -sf "${CURRENT}/bin/mariadb-check" /usr/bin/mariadb-check

        if [ "${CLIENT_ONLY:-0}" -eq 0 ]
        then
                "${LN:-ln}" -sf "${CURRENT}/bin/mariadbd" /usr/sbin/mariadbd
                "${LN:-ln}" -sf "${CURRENT}/bin/mariadbd" /usr/sbin/mysqld
        fi
}

driver_configure_backend() {
        [ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

        "${PRINTF:-printf}" 'basedir = %s\n' "${CURRENT}" >> "${CONFIG_FILE}"
        "${CURRENT}/scripts/mariadb-install-db" --no-defaults --user=mysql --basedir="${CURRENT}" --datadir="${DATADIR}" \
                --auth-root-authentication-method=socket --skip-test-db
}

driver_register_services() {
        "${CAT:-cat}" > "${UNIT}" <<'EOF'
[Unit]
Description=MariaDB database server (Source Build)
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mariadbd --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
        "${CHMOD:-chmod}" 644 "${UNIT}"
}
