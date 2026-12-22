#!/bin/sh
#: Name:        source.sh
#: Purpose:     Modular Oracle MySQL source compilation driver for installing and configuring
#:              MySQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Requires:   build-essential cmake pkg-config wget ca-certificates libssl-dev zlib1g-dev libcurl4-openssl-dev libzstd-dev liblz4-dev libicu-dev libprotobuf-dev protobuf-compiler libncurses-dev libtirpc-dev rpcsvc-proto libprotoc-dev bison flex libudev-dev libsystemd-dev systemd-dev
#:
#: Usage:       . "${HOME}/installation/mysql/drivers/source.sh"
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
MD5SUM="${MD5SUM:-$(command -v md5sum 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/md5sum')}"
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"
UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
PIGZ="${PIGZ:-$(command -v pigz 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/pigz')}"

BASE="/opt/mysql"
RELEASES="${BASE}/releases"
CURRENT="${BASE}/current"
MYSQL_BIN="${MYSQL:-/usr/bin/mysql}"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"
DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mysql/drivers}"
MYSQL_MANIFEST_FILE="${MYSQL_MANIFEST_FILE:-${DRIVER_DIR}/mysql_cmake.manifest}"

CDN_SCHEME="https"
CDN_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "cdn" "mysql" "com")"

MAJOR_MINOR=""
RELEASE_NAME=""
RELEASE_DIR=""
ARCHIVE=""
URL=""
BUILD_JOBS="1"

driver_check_dependencies() {
	[ -r "${MYSQL_MANIFEST_FILE}" ] || die "MySQL CMake manifest not found: ${MYSQL_MANIFEST_FILE}"
	[ -n "${MYSQL_VERSION:-}" ] || die "--version is required for --driver source (e.g. 8.4.4)"

	for CMD in "${WGET:-wget}" "${TAR:-tar}" "${CMAKE}" "${MAKE}" "${CXX}" "${NPROC}" "${MD5SUM}" "${LDCONFIG}" "${UNAME}" "${GZIP:-gzip}" "${AWK:-awk}" "${CUT:-cut}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"
	do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing build/system dependency: ${CMD}"
	done

	MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MYSQL_VERSION}" | "${CUT:-cut}" -d. -f1,2)"
    case "${MYSQL_VERSION}" in
    	*.*.*)
        	;;
        *.*)
        	MYSQL_VERSION="${MYSQL_VERSION}.0"
            ;;
    esac
	RELEASE_NAME="mysql-${MYSQL_VERSION}"
	RELEASE_DIR="${RELEASES}/${RELEASE_NAME}"
	ARCHIVE="${RELEASE_NAME}.tar.gz"

	LIB_DIR="/usr/lib/$("${UNAME}" -m)-linux-gnu"
	if [ ! -e "${LIB_DIR}/libaio.so.1" ] && [ -e "${LIB_DIR}/libaio.so.1t64" ]
	then
		"${LN:-ln}" -s "${LIB_DIR}/libaio.so.1t64" "${LIB_DIR}/libaio.so.1"
	fi
	"${LDCONFIG}"

	CPU_COUNT="$("${NPROC}")"
	MEM_KB="$("${AWK:-awk}" '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '2097152')"
	MAX_RAM_JOBS=$(( MEM_KB / 2097152 ))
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

	ACTIVE_URL="$("${PRINTF:-printf}" "%s://%s/Downloads/MySQL-%s" "${CDN_SCHEME}" "${CDN_HOST}" "${MAJOR_MINOR}")"
	ARCHIVE_URL="$("${PRINTF:-printf}" "%s://%s/archives/mysql-%s" "${CDN_SCHEME}" "${CDN_HOST}" "${MAJOR_MINOR}")"

	if "${WGET:-wget}" --spider -q "${ACTIVE_URL}/${ARCHIVE}"
	then
		URL="${ACTIVE_URL}"
	elif "${WGET:-wget}" --spider -q "${ARCHIVE_URL}/${ARCHIVE}"
	then
		URL="${ARCHIVE_URL}"
	else
		die "Source archive not found on active or archive mirrors: ${ARCHIVE}"
	fi

	log "Downloading ${ARCHIVE} and MD5 manifest to ${WORK_DIR}"
	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}.md5" "${URL}/${ARCHIVE}.md5" || die "Failed to download ${ARCHIVE}.md5"
	EXPECTED_MD5="$("${AWK:-awk}" '{print $1; exit}' "${WORK_DIR}/${ARCHIVE}.md5")"
	[ -n "${EXPECTED_MD5}" ] || die "Checksum not found in ${ARCHIVE}.md5"

	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}" "${URL}/${ARCHIVE}" || die "Download failed: ${ARCHIVE}"
	"${PRINTF:-printf}" '%s  %s\n' "${EXPECTED_MD5}" "${WORK_DIR}/${ARCHIVE}" | "${MD5SUM}" -c - || die "MD5 verification failed"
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

	"${MKDIR:-mkdir}" -p "${RELEASES}" "${BUILD_DIR}"

	MANIFEST_OPTS="$(
		"${TR:-tr}" -d '\r' < "${MYSQL_MANIFEST_FILE}" \
			| "${SED:-sed}" -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
			| "${GREP:-grep}" -v '^$' \
			| "${TR:-tr}" '\n' ' '
	)"

	PATH_ARGS="-Wno-dev -DCMAKE_INSTALL_PREFIX=${RELEASE_DIR} -DMYSQL_DATADIR=${DATADIR} -DMYSQL_UNIX_ADDR=/run/mysqld/mysqld.sock -DSYSCONFDIR=/etc/mysql"
	CMAKE_ARGS="${PATH_ARGS} ${MANIFEST_OPTS}"

	case "${MAJOR_MINOR}" in
		8.0)
			"${MKDIR:-mkdir}" -p "${WORK_DIR}/boost"
			CMAKE_ARGS="${CMAKE_ARGS} -DDOWNLOAD_BOOST=1 -DWITH_BOOST=${WORK_DIR}/boost"
			;;
	esac

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]
	then
		CMAKE_ARGS="${CMAKE_ARGS} -DWITHOUT_SERVER=ON"
	fi
	ALL_CMAKE_ARGS="${CMAKE_ARGS} ${MYSQL_CMAKE_OPTS:-}"

	log "Configuring and compiling Oracle MySQL ${MYSQL_VERSION} using ${MYSQL_MANIFEST_FILE} (jobs: ${BUILD_JOBS})"
	if ! (
		cd "${BUILD_DIR}" || exit 1
		# Word splitting is intentional here for CMake flag list
		# shellcheck disable=SC2086
		"${CMAKE}" "${SRC_DIR}" ${ALL_CMAKE_ARGS} >"${BUILD_LOG}" 2>&1 || exit 1

		AWK_FLAGS=""
		if "${AWK:-awk}" -W version 2>&1 | "${GREP:-grep}" -qi "mawk"
		then
			AWK_FLAGS="-W interactive"
		fi

		"${PRINTF:-printf}" "CMake configuration complete; compiling...\n"
		# Word splitting on AWK_FLAGS is intentional
		# shellcheck disable=SC2086
		"${MAKE}" -j"${BUILD_JOBS}" 2>&1 \
			| "${TEE:-tee}" -a "${BUILD_LOG}" \
			| "${AWK:-awk}" ${AWK_FLAGS} '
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

		# Verify make reached 100% even inside the POSIX pipeline
		"${GREP:-grep}" -q '^\[100%\]' "${BUILD_LOG}" || exit 1

		"${PRINTF:-printf}" "Installing compiled binaries...\n"
		"${MAKE}" install >>"${BUILD_LOG}" 2>&1 || exit 1
	)
	then
		"${GREP:-grep}" -n -C 8 "CMake Error" "${BUILD_LOG}" >&2 || "${TAIL:-tail}" -n 40 "${BUILD_LOG}" >&2 || true
		die "Oracle MySQL source compilation failed"
	fi

	"${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"
	"${CHMOD:-chmod}" -R 755 "${BASE}" "${RELEASES}" "${RELEASE_DIR}"
	"${LN:-ln}" -sfn "${RELEASE_DIR}" "${CURRENT}"

	if [ -d "${CURRENT}/lib" ]
	then
		"${PRINTF:-printf}" '%s\n' "${CURRENT}/lib" > /etc/ld.so.conf.d/mysql.conf
		"${LDCONFIG}"
	fi

	"${LN:-ln}" -sf "${CURRENT}/bin/mysql" /usr/bin/mysql
	"${LN:-ln}" -sf "${CURRENT}/bin/mysqladmin" /usr/bin/mysqladmin
	"${LN:-ln}" -sf "${CURRENT}/bin/mysqldump" /usr/bin/mysqldump
	"${LN:-ln}" -sf "${CURRENT}/bin/mysqlcheck" /usr/bin/mysqlcheck

	if [ "${CLIENT_ONLY:-0}" -eq 0 ]
	then
		"${LN:-ln}" -sf "${CURRENT}/bin/mysqld" /usr/sbin/mysqld
	fi
}



driver_configure_backend() {
	[ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

	"${PRINTF:-printf}" 'basedir = %s\n' "${CURRENT}" >> "${CONFIG_FILE}"
	"${CURRENT}/bin/mysqld" --defaults-file=/etc/mysql/my.cnf --initialize-insecure --user=mysql --datadir="${DATADIR}"
}


driver_register_services() {
	"${CAT:-cat}" > "${UNIT}" <<'EOF'
[Unit]
Description=Oracle MySQL Community Server (Source Build)
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mysqld --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
	"${CHMOD:-chmod}" 644 "${UNIT}"
}

