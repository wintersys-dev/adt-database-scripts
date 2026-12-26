#!/bin/sh
#: Name:        tarball.sh
#: Purpose:     Official precompiled binary tarball driver for MariaDB (with SHA-256 verification)
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.0
#: Requires:    wget ca-certificates libaio1t64 libncurses6 libssl3t64 libnuma1 libjemalloc2

MARIADB_RELEASES_DIR="/opt/mariadb/releases"
MARIADB_CURRENT_LINK="/opt/mariadb/current"

driver_check_dependencies() {
	[ -n "${MARIADB_VERSION}" ] && [ "${MARIADB_VERSION}" != "auto" ] \
		|| die "--version X.Y.Z is required for --driver tarball (e.g. 11.4.4)"
	case "${MARIADB_VERSION}" in *.*.*) ;; *) die "Full X.Y.Z version required for --driver tarball (got: ${MARIADB_VERSION})" ;; esac
	for CMD in "${WGET:-wget}" sha256sum "${AWK:-awk}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done
	[ -x /usr/bin/tar ] || die "Missing /usr/bin/tar"
}

driver_check_existing() {
	[ ! -e "${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}" ] || die "Release directory already exists: ${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}"
}

driver_acquire_software() {
	case "${ARCH}" in
		x86_64)  TAR_ARCH="x86_64" ;;
		aarch64) TAR_ARCH="aarch64" ;;
	esac

	PROTO="https://"
	SUB="archive"
	DOM="mariadb"
	TLD="org"
	TARBALL="mariadb-${MARIADB_VERSION}-linux-systemd-${TAR_ARCH}.tar.gz"
	BASE_URL="${PROTO}${SUB}.${DOM}.${TLD}/mariadb-${MARIADB_VERSION}/bintar-linux-systemd-${TAR_ARCH}"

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
	EXTRACTED_DIR="${TMP}/mariadb-${MARIADB_VERSION}-linux-systemd-${TAR_ARCH}"
	[ -d "${EXTRACTED_DIR}" ] || die "Extracted tarball directory not found: ${EXTRACTED_DIR}"

	RELEASE_DIR="${MARIADB_RELEASES_DIR}/mariadb-${MARIADB_VERSION}"
	"${MKDIR:-mkdir}" -p "${MARIADB_RELEASES_DIR}"
	"${MV:-mv}" "${EXTRACTED_DIR}" "${RELEASE_DIR}"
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
Description=MariaDB ${MARIADB_VERSION} Database Server (Binary Tarball)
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





