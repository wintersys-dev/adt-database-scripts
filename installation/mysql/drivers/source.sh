#!/bin/sh
#: Name:        source.sh
#: Purpose:     CMake source compilation driver for Oracle MySQL (with Boost & live progress heartbeat)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.1
#: Requires:    build-essential cmake ninja-build bison wget ca-certificates pkg-config libssl-dev libncurses-dev zlib1g-dev libcurl4-openssl-dev libicu-dev libzstd-dev liblz4-dev libsystemd-dev systemd-dev libudev-dev libtirpc-dev rpcsvc-proto

MYSQL_MANIFEST_BUILD="${MYSQL_MANIFEST_BUILD:-${MANIFEST_DIR}/mysql_cmake.manifest}"
MYSQL_RELEASES_DIR="/opt/mysql/releases"
MYSQL_CURRENT_LINK="/opt/mysql/current"

driver_check_dependencies() {
	[ -n "${MYSQL_VERSION}" ] && [ "${MYSQL_VERSION}" != "auto" ] \
		|| die "--version is required for --driver source (e.g. 26.10.0.1 or 8.4.4)"
	case "${MYSQL_VERSION}" in *.*.*) ;; *) die "Full version required for --driver source (got: ${MYSQL_VERSION})" ;; esac
	[ -r "${MYSQL_MANIFEST_BUILD}" ] || die "Missing CMake manifest: ${MYSQL_MANIFEST_BUILD}"

	for CMD in "${WGET:-wget}" cmake ninja "${NPROC}" "${AWK:-awk}" "${SED:-sed}" "${TAIL:-tail}" "${WC:-wc}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing build dependency: ${CMD}"
	done
	[ -x /usr/bin/tar ] || die "Missing /usr/bin/tar"
}

driver_check_existing() {
	[ ! -e "${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}" ] || die "Release directory already exists: ${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}"
}

driver_acquire_software() {
	MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MYSQL_VERSION}" | "${AWK:-awk}" -F. '{print $1"."$2}')"
	PROTO="https://"
	SUB="dev"
	DOM="mysql"
	TLD="com"
	TARBALL="mysql-${MYSQL_VERSION}.tar.gz"
	DL_URL="${PROTO}${SUB}.${DOM}.${TLD}/get/Downloads/MySQL-${MAJOR_MINOR}/${TARBALL}"

	log "Downloading ${TARBALL}"
	"${WGET:-wget}" -q -O "${TMP}/${TARBALL}" "${DL_URL}" \
		|| die "Failed to download ${DL_URL}"

	log "Extracting ${TARBALL}"
	TAR_OPTIONS="" /usr/bin/tar -xzf "${TMP}/${TARBALL}" -C "${TMP}" || die "Failed to extract ${TARBALL}"
}

driver_install_software() {
	SRC_DIR="${TMP}/mysql-${MYSQL_VERSION}"
	[ -d "${SRC_DIR}" ] || die "Extracted source directory not found: ${SRC_DIR}"

	RELEASE_DIR="${MYSQL_RELEASES_DIR}/mysql-${MYSQL_VERSION}"
	BUILD_DIR="${TMP}/cmake-build"
	BUILD_LOG="${TMP}/mysql-build.log"
	"${MKDIR:-mkdir}" -p "${RELEASE_DIR}" "${BUILD_DIR}" "${TMP}/boost"

	BUILD_JOBS="$("${NPROC}" 2>/dev/null || "${PRINTF:-printf}" '1')"
	CLIENT_FLAG=""
	[ "${CLIENT_ONLY}" -eq 1 ] && CLIENT_FLAG="-DWITHOUT_SERVER=ON"

	log "Configuring and compiling Oracle MySQL ${MYSQL_VERSION} with Ninja (jobs: ${BUILD_JOBS})"
	if ! (
		cd "${BUILD_DIR}" || exit 1
		set -- \
			-G Ninja \
			-DCMAKE_INSTALL_PREFIX="${RELEASE_DIR}" \
			-DMYSQL_DATADIR="${DATADIR}" \
			-DMYSQL_UNIX_ADDR=/run/mysqld/mysqld.sock \
			-DSYSCONFDIR=/etc/mysql \
			-DDOWNLOAD_BOOST=1 \
			-DWITH_BOOST="${TMP}/boost" \
			${CLIENT_FLAG}

		while IFS= read -r LINE || [ -n "${LINE}" ]; do
			LINE="$("${PRINTF:-printf}" '%s' "${LINE}" | "${SED:-sed}" -e 's/[[:space:]]*#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
			[ -n "${LINE}" ] || continue
			eval "set -- \"\$@\" ${LINE}"
		done < "${MYSQL_MANIFEST_BUILD}"

		(
			while :; do
				sleep 30
				[ -f "${BUILD_LOG}" ] && "${PRINTF:-printf}" "  ... still compiling MySQL %s (%s log lines)\n" "${MYSQL_VERSION}" "$("${WC:-wc}" -l < "${BUILD_LOG}")"
			done
		) &
		HEARTBEAT_PID=$!
		trap 'kill "${HEARTBEAT_PID}" 2>/dev/null || true' EXIT

		cmake "$@" "${SRC_DIR}" >"${BUILD_LOG}" 2>&1 || exit 1
		ninja -j"${BUILD_JOBS}" >>"${BUILD_LOG}" 2>&1 || exit 1
		ninja install >>"${BUILD_LOG}" 2>&1 || exit 1
	)
	then
		"${TAIL:-tail}" -n 40 "${BUILD_LOG}" >&2 || true
		die "MySQL CMake compilation failed"
	fi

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
Description=Oracle MySQL ${MYSQL_VERSION} Database Server (Source Build)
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



