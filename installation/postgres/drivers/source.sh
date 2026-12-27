#!/bin/sh
#: Name:        source.sh
#: Purpose:     Autotools source compilation driver for PostgreSQL (with SHA-256 verification)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
#: Requires:    build-essential bison flex wget ca-certificates pkg-config libssl-dev libreadline-dev zlib1g-dev libicu-dev liblz4-dev libzstd-dev libxml2-dev libxslt1-dev uuid-dev libsystemd-dev systemd-dev

PG_MANIFEST_BUILD="${PG_MANIFEST_BUILD:-${MANIFEST_DIR}/postgresql_configure.manifest}"
PG_RELEASES_DIR="/opt/postgresql/releases"
PG_CURRENT_LINK="/opt/postgresql/current"

driver_check_dependencies() {
	[ -n "${PG_VERSION}" ] && [ "${PG_VERSION}" != "auto" ] \
		|| die "--version X.Y is required for --driver source (e.g. 17.4)"
	case "${PG_VERSION}" in *.*) ;; *) die "Full X.Y version required for --driver source (got: ${PG_VERSION})" ;; esac
	[ -r "${PG_MANIFEST_BUILD}" ] || die "Missing configure manifest: ${PG_MANIFEST_BUILD}"

	for CMD in "${WGET:-wget}" sha256sum make "${NPROC}" "${AWK:-awk}" "${SED:-sed}" "${TAIL:-tail}" "${WC:-wc}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing build dependency: ${CMD}"
	done
	[ -x /usr/bin/tar ] || die "Missing /usr/bin/tar"
}

driver_check_existing() {
	[ ! -e "${PG_RELEASES_DIR}/postgresql-${PG_VERSION}" ] || die "Release directory already exists: ${PG_RELEASES_DIR}/postgresql-${PG_VERSION}"
}

driver_acquire_software() {
	PROTO="https://"
	SUB="ftp"
	DOM="postgresql"
	TLD="org"
	TARBALL="postgresql-${PG_VERSION}.tar.bz2"
	DL_URL="${PROTO}${SUB}.${DOM}.${TLD}/pub/source/v${PG_VERSION}/${TARBALL}"

	log "Downloading ${TARBALL}"
	"${WGET:-wget}" -q -O "${TMP}/${TARBALL}" "${DL_URL}" \
		|| die "Failed to download ${DL_URL}"

	if "${WGET:-wget}" -q -O "${TMP}/${TARBALL}.sha256" "${DL_URL}.sha256" 2>/dev/null; then
		EXPECTED_SHA="$("${AWK:-awk}" '{print $1}' "${TMP}/${TARBALL}.sha256")"
		ACTUAL_SHA="$(sha256sum "${TMP}/${TARBALL}" | "${AWK:-awk}" '{print $1}')"
		[ "${ACTUAL_SHA}" = "${EXPECTED_SHA}" ] || die "SHA-256 checksum mismatch for ${TARBALL}"
	fi

	log "Extracting ${TARBALL}"
	TAR_OPTIONS="" /usr/bin/tar -xjf "${TMP}/${TARBALL}" -C "${TMP}" || die "Failed to extract ${TARBALL}"
}

driver_install_software() {
	SRC_DIR="${TMP}/postgresql-${PG_VERSION}"
	[ -d "${SRC_DIR}" ] || die "Extracted source directory not found: ${SRC_DIR}"

	RELEASE_DIR="${PG_RELEASES_DIR}/postgresql-${PG_VERSION}"
	BUILD_LOG="${TMP}/postgresql-build.log"
	"${MKDIR:-mkdir}" -p "${RELEASE_DIR}"

	BUILD_JOBS="$("${NPROC}" 2>/dev/null || "${PRINTF:-printf}" '1')"

	log "Configuring and compiling PostgreSQL ${PG_VERSION} (jobs: ${BUILD_JOBS})"
	if ! (
		cd "${SRC_DIR}" || exit 1
		set -- --prefix="${RELEASE_DIR}" --sysconfdir=/etc/postgresql

		while IFS= read -r LINE || [ -n "${LINE}" ]; do
			LINE="$("${PRINTF:-printf}" '%s' "${LINE}" | "${SED:-sed}" -e 's/[[:space:]]*#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
			[ -n "${LINE}" ] || continue
			eval "set -- \"\$@\" ${LINE}"
		done < "${PG_MANIFEST_BUILD}"

		(
			while :; do
				sleep 30
				[ -f "${BUILD_LOG}" ] && "${PRINTF:-printf}" "  ... still compiling PostgreSQL %s (%s log lines)\n" "${PG_VERSION}" "$("${WC:-wc}" -l < "${BUILD_LOG}")"
			done
		) &
		HEARTBEAT_PID=$!
		trap 'kill "${HEARTBEAT_PID}" 2>/dev/null || true' EXIT

		./configure "$@" >"${BUILD_LOG}" 2>&1 || exit 1
		if [ "${CLIENT_ONLY}" -eq 1 ]; then
			make -C src/bin -j"${BUILD_JOBS}" >>"${BUILD_LOG}" 2>&1 || exit 1
			make -C src/interfaces -j"${BUILD_JOBS}" >>"${BUILD_LOG}" 2>&1 || exit 1
			make -C src/bin install >>"${BUILD_LOG}" 2>&1 || exit 1
			make -C src/interfaces install >>"${BUILD_LOG}" 2>&1 || exit 1
		else
			make world-bin -j"${BUILD_JOBS}" >>"${BUILD_LOG}" 2>&1 || exit 1
			make install-world-bin >>"${BUILD_LOG}" 2>&1 || exit 1
		fi
	)
	then
		"${TAIL:-tail}" -n 40 "${BUILD_LOG}" >&2 || true
		die "PostgreSQL compilation failed"
	fi

	"${CHOWN:-chown}" -R root:root "${RELEASE_DIR}"
	"${LN:-ln}" -sfn "${RELEASE_DIR}" "${PG_CURRENT_LINK}"

	PG_BIN_DIR="${PG_CURRENT_LINK}/bin"
	POSTGRES_BIN="${PG_BIN_DIR}/postgres"
	INITDB_BIN="${PG_BIN_DIR}/initdb"
	PSQL_BIN="/usr/bin/psql"
	SERVICE_NAME="postgresql"

	for BIN in psql pg_dump pg_dumpall pg_restore pg_isready pg_ctl postgres initdb; do
		[ -x "${PG_CURRENT_LINK}/bin/${BIN}" ] && "${LN:-ln}" -sfn "${PG_CURRENT_LINK}/bin/${BIN}" "/usr/bin/${BIN}"
	done

	"${PRINTF:-printf}" '%s/lib\n' "${PG_CURRENT_LINK}" > /etc/ld.so.conf.d/postgresql.conf
	ldconfig
}

driver_register_services() {
	"${CAT:-cat}" > "${UNIT}" <<EOF
[Unit]
Description=PostgreSQL ${PG_VERSION} Database Server (Source Build)
After=network.target

[Service]
Type=notify
User=${PG_USER}
Group=${PG_GROUP}
RuntimeDirectory=postgresql
RuntimeDirectoryMode=0755
ExecStart=${PG_CURRENT_LINK}/bin/postgres -D ${DATADIR} -c config_file=${CONFIG_FILE}
ExecReload=/bin/kill -HUP \$MAINPID
KillMode=mixed
KillSignal=SIGINT
TimeoutSec=0
Restart=on-abnormal

[Install]
WantedBy=multi-user.target
EOF
	"${CHMOD:-chmod}" 644 "${UNIT}"
}




