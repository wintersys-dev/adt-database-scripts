#!/bin/sh
#: Name:        tarball.sh
#: Purpose:     Modular Oracle MySQL binary tarball driver for installing and configuring
#:              MySQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Requires:    wget ca-certificates xz-utils libnuma1 libncurses6 libaio1t64
#:
#: Usage:       . "${HOME}/installation/mysql/drivers/tarball.sh"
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

# Fallback resolution for binaries not defined in Environment.sh
XZ="${XZ:-$(command -v xz 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/xz')}"
MD5SUM="${MD5SUM:-$(command -v md5sum 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/md5sum')}"
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"
UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"

BASE="/opt/mysql"
RELEASES="${BASE}/releases"
CURRENT="${BASE}/current"
MYSQL_BIN="${MYSQL:-/usr/bin/mysql}"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"
DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mysql/drivers}"

# Assemble CDN host dynamically so browser auto-linkers never rewrite or strip it
CDN_SCHEME="https"
CDN_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "cdn" "mysql" "com")"

MAJOR_MINOR=""
RELEASE_NAME=""
RELEASE_DIR=""
ARCHIVE=""
URL=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
	[ -n "${MYSQL_VERSION:-}" ] || die "--version is required for --driver tarball (e.g. 8.4.4)"

	for CMD in "${WGET:-wget}" "${TAR:-tar}" "${XZ}" "${MD5SUM}" "${LDCONFIG}" "${UNAME}" "${AWK:-awk}" "${CUT:-cut}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"
	do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done

	MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MYSQL_VERSION}" | "${CUT:-cut}" -d. -f1,2)"
    case "${MYSQL_VERSION}" in
    	*.*.*)
        	;;
        *.*)
        	MYSQL_VERSION="${MYSQL_VERSION}.0"
            ;;
    esac
	RELEASE_NAME="mysql-${MYSQL_VERSION}-linux-glibc2.28-${ARCH}"
	RELEASE_DIR="${RELEASES}/${RELEASE_NAME}"
	ARCHIVE="${RELEASE_NAME}.tar.xz"
	URL="$("${PRINTF:-printf}" "%s://%s/archives/mysql-%s" "${CDN_SCHEME}" "${CDN_HOST}" "${MAJOR_MINOR}")"

	LIB_DIR="/usr/lib/$("${UNAME}" -m)-linux-gnu"
	if [ ! -e "${LIB_DIR}/libaio.so.1" ] && [ -e "${LIB_DIR}/libaio.so.1t64" ]
	then
		"${LN:-ln}" -s "${LIB_DIR}/libaio.so.1t64" "${LIB_DIR}/libaio.so.1"
	fi
	"${LDCONFIG}"
}

# ==================================================
# Existing installation checks
# ==================================================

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

# ==================================================
# Acquire MySQL tarball and verify MD5 checksum
# ==================================================

driver_acquire_software() {
	WORK_DIR="${TMP:-/tmp}"
	ACTIVE_URL="$("${PRINTF:-printf}" "%s://%s/Downloads/MySQL-%s" "${CDN_SCHEME}" "${CDN_HOST}" "${MAJOR_MINOR}")"
	ARCHIVE_URL="$("${PRINTF:-printf}" "%s://%s/archives/mysql-%s" "${CDN_SCHEME}" "${CDN_HOST}" "${MAJOR_MINOR}")"

	if "${WGET:-wget}" --spider -q "${ACTIVE_URL}/${ARCHIVE}"
	then
		URL="${ACTIVE_URL}"
	elif "${WGET:-wget}" --spider -q "${ARCHIVE_URL}/${ARCHIVE}"
	then
		URL="${ARCHIVE_URL}"
	else
		die "Archive not found on active or archive mirrors: ${ARCHIVE}"
	fi

	log "Downloading ${ARCHIVE} and MD5 manifest to ${WORK_DIR}"
	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}.md5" "${URL}/${ARCHIVE}.md5" || die "Failed to download ${ARCHIVE}.md5"
	EXPECTED_MD5="$("${AWK:-awk}" '{print $1; exit}' "${WORK_DIR}/${ARCHIVE}.md5")"
	[ -n "${EXPECTED_MD5}" ] || die "Checksum not found in ${ARCHIVE}.md5"

	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}" "${URL}/${ARCHIVE}" || die "Download failed: ${ARCHIVE}"
	"${PRINTF:-printf}" '%s  %s\n' "${EXPECTED_MD5}" "${WORK_DIR}/${ARCHIVE}" | "${MD5SUM}" -c - || die "MD5 verification failed"
}

# ==================================================
# Extract binaries and link system paths
# ==================================================

driver_install_software() {
	WORK_DIR="${TMP:-/tmp}"

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]
	then
		"${MKDIR:-mkdir}" -p "${RELEASE_DIR}"
		TAR_OPTIONS="" "${XZ}" -dc "${WORK_DIR}/${ARCHIVE}" | TAR_OPTIONS="" /usr/bin/tar -xf - -C "${RELEASE_DIR}" --strip-components=1 \
			--wildcards '*/bin/mysql' '*/bin/mysqladmin' '*/bin/mysqldump' '*/bin/mysqlcheck' '*/lib/*'
	else
		"${MKDIR:-mkdir}" -p "${RELEASES}"
		TAR_OPTIONS="" "${XZ}" -dc "${WORK_DIR}/${ARCHIVE}" | TAR_OPTIONS="" /usr/bin/tar -xf - -C "${RELEASES}"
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

# ==================================================
# Backend configuration
# ==================================================

driver_configure_backend() {
	[ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

	"${CAT:-cat}" >> "${CONFIG_FILE}" <<EOF
user = mysql
basedir = ${CURRENT}
datadir = ${DATADIR}
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
log-error = ${LOGDIR}/error.log
EOF
	"${CURRENT}/bin/mysqld" --defaults-file=/etc/mysql/my.cnf --initialize-insecure --user=mysql --datadir="${DATADIR}"
}

# ==================================================
# Service registration
# ==================================================

driver_register_services() {
	"${CAT:-cat}" > "${UNIT}" <<'EOF'
[Unit]
Description=Oracle MySQL Community Server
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



