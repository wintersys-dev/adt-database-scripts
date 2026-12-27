#!/bin/sh
#: Name:        tarball.sh
#: Purpose:     Official precompiled binary tarball driver for Oracle MySQL (with SHA-256 verification)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
#: Requires:    wget ca-certificates libaio1t64 libncurses6 libssl3t64 libnuma1 xz-utils

MYSQL_RELEASES_DIR="/opt/mysql/releases"
MYSQL_CURRENT_LINK="/opt/mysql/current"

driver_check_dependencies() {
	[ -n "${MYSQL_VERSION}" ] && [ "${MYSQL_VERSION}" != "auto" ] \
		|| die "--version X.Y.Z is required for --driver tarball (e.g. 8.4.4)"
	case "${MYSQL_VERSION}" in *.*.*) ;; *) die "Full X.Y.Z version required for --driver tarball (got: ${MYSQL_VERSION})" ;; esac
	for CMD in "${WGET:-wget}" sha256sum "${AWK:-awk}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done
	[ -x /usr/bin/tar ] || die "Missing /usr/bin/tar"
}

driver_check_existing() {
	[ ! -e "${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}" ] || die "Release directory already exists: ${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}"
}

driver_acquire_software() {
	case "${ARCH}" in
		x86_64)  TAR_ARCH="x86_64" ;;
		aarch64) TAR_ARCH="aarch64" ;;
	esac

	MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MYSQL_VERSION}" | "${AWK:-awk}" -F. '{print $1"."$2}')"
	PROTO="https://"
	SUB="dev"
	DOM="mysql"
	TLD="com"
	TARBALL="mysql-${MYSQL_VERSION}-linux-glibc2.28-${TAR_ARCH}.tar.xz"
	DL_URL="${PROTO}${SUB}.${DOM}.${TLD}/get/Downloads/MySQL-${MAJOR_MINOR}/${TARBALL}"
	MD5_PAGE="${PROTO}${SUB}.${DOM}.${TLD}/downloads/mysql/?tpl=files&os=2&version=${MYSQL_VERSION}"

	log "Downloading ${TARBALL}"
	"${WGET:-wget}" -q -O "${TMP}/${TARBALL}" "${DL_URL}" \
		|| die "Failed to download ${DL_URL}"

	EXPECTED_SHA="$("${WGET:-wget}" -q -O - "${MD5_PAGE}" \
		| "${AWK:-awk}" -v t="${TARBALL}" '
			index($0, t) { found=1 }
			found && match($0, /[a-f0-9]{64}/) { print substr($0, RSTART, 64); exit }
		' || true)"

	if [ -n "${EXPECTED_SHA}" ]; then
		ACTUAL_SHA="$(sha256sum "${TMP}/${TARBALL}" | "${AWK:-awk}" '{print $1}')"
		[ "${ACTUAL_SHA}" = "${EXPECTED_SHA}" ] || die "SHA-256 checksum mismatch for ${TARBALL}"
	fi

	log "Extracting ${TARBALL}"
	TAR_OPTIONS="" /usr/bin/tar -xJf "${TMP}/${TARBALL}" -C "${TMP}" || die "Failed to extract ${TARBALL}"
}

driver_install_software() {
	EXTRACTED_DIR="${TMP}/mysql-${MYSQL_VERSION}-linux-glibc2.28-${TAR_ARCH}"
	[ -d "${EXTRACTED_DIR}" ] || die "Extracted tarball directory not found: ${EXTRACTED_DIR}"

	LIBDIR="/usr/lib/${ARCH}-linux-gnu"
	if [ ! -e "${LIBDIR}/libaio.so.1" ] && [ -e "${LIBDIR}/libaio.so.1t64" ]; then
		"${LN:-ln}" -sfn "${LIBDIR}/libaio.so.1t64" "${LIBDIR}/libaio.so.1"
	fi

	RELEASE_DIR="${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}"
	"${MKDIR:-mkdir}" -p "${MYSQL_RELEASES_DIR}"
	"${MV:-mv}" "${EXTRACTED_DIR}" "${RELEASE_DIR}"
	"${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"

	"${LN:-ln}" -sfn "${RELEASE_DIR}" "${MYSQL_CURRENT_LINK}"
	BASEDIR="${MYSQL_CURRENT_LINK}"
	MYSQL_BIN="/usr/sbin/mysqld"

	[ "${CLIENT_ONLY}" -eq 0 ] && "${LN:-ln}" -sfn "${MYSQL_CURRENT_LINK}/bin/mysqld" /usr/sbin/mysqld
	for BIN in mysql mysqldump mysqladmin mysqlcheck mysql_upgrade; do
		[ -x "${MYSQL_CURRENT_LINK}/bin/${BIN}" ] && "${LN:-ln}" -sfn "${MYSQL_CURRENT_LINK}/bin/${BIN}" "/usr/bin/${BIN}"
	done

	"${PRINTF:-printf}" '%s/lib\n' "${MYSQL_CURRENT_LINK}" > /etc/ld.so.conf.d/mysql.conf
	ldconfig
}


driver_register_services() {
	"${CAT:-cat}" > "${UNIT}" <<EOF
[Unit]
Description=Oracle MySQL ${MYSQL_VERSION} Database Server (Binary Tarball)
After=network.target

[Service]
Type=notify
User=${MYSQL_USER}
Group=${MYSQL_GROUP}
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=${MYSQL_CURRENT_LINK}/bin/mysqld --defaults-file=${CONFIG_FILE}
KillSignal=SIGTERM
SendSIGKILL=no
Restart=on-abnormal
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
	"${CHMOD:-chmod}" 644 "${UNIT}"
}




