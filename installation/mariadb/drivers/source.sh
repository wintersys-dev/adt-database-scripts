#!/bin/sh
#: Name:        source.sh
#: Purpose:     CMake source compilation driver for MariaDB (with SHA-256 verification & live progress heartbeat)
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.0
#: Requires:    build-essential cmake ninja-build bison wget ca-certificates pkg-config libssl-dev libncurses-dev libpcre2-dev zlib1g-dev libsystemd-dev libjemalloc-dev libfmt-dev

MARIADB_MANIFEST_BUILD="${MARIADB_MANIFEST_BUILD:-${DRIVER_DIR}/mariadb_cmake.manifest}"
MARIADB_RELEASES_DIR="/opt/mariadb/releases"
MARIADB_CURRENT_LINK="/opt/mariadb/current"

driver_check_dependencies() {
	[ -n "${MARIADB_VERSION}" ] && [ "${MARIADB_VERSION}" != "auto" ] \
		|| die "--version X.Y.Z is required for --driver source (e.g. 11.4.4)"
	case "${MARIADB_VERSION}" in *.*.*) ;; *) die "Full X.Y.Z version required for --driver source (got: ${MARIADB_VERSION})" ;; esac
	[ -r "${MARIADB_MANIFEST_BUILD}" ] || die "Missing CMake manifest: ${MARIADB_MANIFEST_BUILD}"

	for CMD in "${WGET:-wget}" sha256sum cmake ninja "${NPROC}" "${AWK:-awk}" "${SED:-sed}" "${TAIL:-tail}" "${WC:-wc}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing build dependency: ${CMD}"
	done
	[ -x /usr/bin/tar ] || die "Missing /usr/bin/tar"
}

driver_check_existing() {
	[ ! -e "${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}" ] || die "Release directory already exists: ${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}"
}

driver_acquire_software() {
	PROTO="https://"
	SUB="archive"
	DOM="mariadb"
	TLD="org"
	TARBALL="mariadb-${MARIADB_VERSION}.tar.gz"
	BASE_URL="${PROTO}${SUB}.${DOM}.${TLD}/mariadb-${MARIADB_VERSION}/source"

	log "Downloading ${TARBALL} and SHA-256 checksums"
	"${WGET:-wget}" -q -O "${TMP}/${TARBALL}" "${BASE_URL}/${TARBALL}" \
		|| die "Failed to download ${BASE_URL}/${TARBALL}"
	"${WGET:-wget}" -q -O "${TMP}/sha256sums.txt" "${BASE_URL}/sha256sums.txt" \
		|| die "Failed to download ${BASE_URL}/sha256sums.txt"

	EXPECTED_SHA="$("${AWK:-awk}" -v t="${TARBALL}" '$2 == t || $2 == "*"t {print $1; exit}' "${TMP}/sha256sums.txt")"
	[ -n "${EXPECTED_SHA}" ] || die "Unable to find checksum for ${TARBALL} in sha256sums.txt"

	ACTUAL_SHA="$(sha256sum "${TMP}/${TARBALL}" | "${AWK:-awk}" '{print $1}')"
	[ "${ACTUAL_SHA}" = "${EXPECTED_SHA}" ] || die "SHA-256 checksum mismatch for ${TARBALL}"

	log "Extracting ${TARBALL}"
	TAR_OPTIONS="" /usr/bin/tar -xzf "${TMP}/${TARBALL}" -C "${TMP}" || die "Failed to extract ${TARBALL}"
}


driver_install_software() {
	SRC_DIR="${TMP}/mariadb-${MARIADB_VERSION}"
	[ -d "${SRC_DIR}" ] || die "Extracted source directory not found: ${SRC_DIR}"

	RELEASE_DIR="${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}"
	BUILD_DIR="${TMP}/cmake-build"
	BUILD_LOG="${TMP}/mariadb-build.log"
	"${MKDIR:-mkdir}" -p "${RELEASE_DIR}" "${BUILD_DIR}"

	BUILD_JOBS="$("${NPROC}" 2>/dev/null || "${PRINTF:-printf}" '1')"

	log "Configuring and compiling MariaDB ${MARIADB_VERSION} with Ninja (jobs: ${BUILD_JOBS})"
	if ! (
		cd "${BUILD_DIR}" || exit 1
		set -- \
			-G Ninja \
			-DCMAKE_INSTALL_PREFIX="${RELEASE_DIR}" \
			-DMYSQL_DATADIR="${DATADIR}" \
			-DMYSQL_UNIX_ADDR=/run/mysqld/mysqld.sock \
			-DSYSCONFDIR=/etc/mysql \
			-DDEFAULT_CHARSET=utf8mb4 \
			-DDEFAULT_COLLATION=utf8mb4_unicode_ci

		while IFS= read -r LINE || [ -n "${LINE}" ]; do
			LINE="$("${PRINTF:-printf}" '%s' "${LINE}" | "${SED:-sed}" -e 's/[[:space:]]*#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
			[ -n "${LINE}" ] || continue
			eval "set -- \"\$@\" ${LINE}"
		done < "${MARIADB_MANIFEST_BUILD}"

		(
			while :; do
				sleep 30
				[ -f "${BUILD_LOG}" ] && "${PRINTF:-printf}" "  ... still compiling MariaDB %s (%s log lines)\n" "${MARIADB_VERSION}" "$("${WC:-wc}" -l < "${BUILD_LOG}")"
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
		die "MariaDB CMake compilation failed"
	fi

	"${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"
	"${LN:-ln}" -sfn "${RELEASE_DIR}" "${MARIADB_CURRENT_LINK}"
	BASEDIR="${MARIADB_CURRENT_LINK}"
	MARIADB_BIN="/usr/sbin/mariadbd"

	"${LN:-ln}" -sfn "${MARIADB_CURRENT_LINK}/bin/mariadbd" /usr/sbin/mariadbd
	"${LN:-ln}" -sfn "${MARIADB_CURRENT_LINK}/bin/mariadbd" /usr/sbin/mysqld
	for BIN in mariadb mariadb-dump mariadb-admin mariadb-check mariadb-upgrade mariadb-secure-installation; do
		[ -x "${MARIADB_CURRENT_LINK}/bin/${BIN}" ] && "${LN:-ln}" -sfn "${MARIADB_CURRENT_LINK}/bin/${BIN}" "/usr/bin/${BIN}"
	done

	"${PRINTF:-printf}" '%s/lib\n' "${MARIADB_CURRENT_LINK}" > /etc/ld.so.conf.d/mariadb.conf
	ldconfig
}

driver_register_services() {
	"${CAT:-cat}" > "${UNIT}" <<EOF
[Unit]
Description=MariaDB ${MARIADB_VERSION} Database Server (Source Build)
After=network.target

[Service]
Type=notify
User=${MARIADB_USER}
Group=${MARIADB_GROUP}
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=${MARIADB_CURRENT_LINK}/bin/mariadbd --defaults-file=${CONFIG_FILE}
KillSignal=SIGTERM
SendSIGKILL=no
Restart=on-abnormal
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
	"${CHMOD:-chmod}" 644 "${UNIT}"
}

