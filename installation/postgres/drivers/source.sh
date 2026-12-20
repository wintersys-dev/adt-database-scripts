#!/bin/sh
#: Name:        source.sh
#: Purpose:     Modular PostgreSQL source compilation driver for installing and configuring
#:              PostgreSQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/postgres_drivers/source.sh"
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

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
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
DRIVER_SELF_DIR="${DRIVER_DIR:-${HOME}/installation/postgres_drivers}"
PG_MANIFEST_FILE="${PG_MANIFEST_FILE:-${DRIVER_SELF_DIR}/postgresql_configure.manifest}"

# Browser-proof URL assembly
PG_SCHEME="https"
FTP_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "ftp" "postgresql" "org")
DOCS_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "www" "postgresql" "org")

RESOLVED_PG_MAJOR=""
RESOLVED_PG_FULL=""
RELEASE_DIR=""
PG_BIN=""
PSQL_BIN=""
PG_ISREADY_BIN=""
ARCHIVE=""
SRC_DIR=""
BUILD_JOBS="1"

# ==================================================
# Dependency & build-tool checks
# ==================================================

driver_check_dependencies() {
	[ -r "$PG_MANIFEST_FILE" ] || die "PostgreSQL configure manifest not found: $PG_MANIFEST_FILE"
	[ -n "${PG_VERSION:-}" ] || die "--version is required for --driver source (e.g. 17.4 or 18.1)"

	for CMD in "${WGET:-wget}" "${TAR:-tar}" "${SHA256SUM:-sha256sum}" "$MAKE" "$CC" "$NPROC" "$USERADD" "$GROUPADD" "$GETENT" "$SU" "$LDCONFIG" "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${LN:-ln}"; do
		command -v "$CMD" >/dev/null 2>&1 || die "Missing build/system dependency: $CMD"
	done

	RESOLVED_PG_FULL="$PG_VERSION"
	RESOLVED_PG_MAJOR="$("${PRINTF:-printf}" '%s' "$RESOLVED_PG_FULL" | "${CUT:-cut}" -d. -f1)"

	RELEASE_DIR="${RELEASES}/postgresql-${RESOLVED_PG_FULL}"
	PG_BIN="${CURRENT}/bin"
	PSQL_BIN="/usr/bin/psql"
	PG_ISREADY_BIN="/usr/bin/pg_isready"

	# Calculate RAM-safe parallel make jobs (cap at 1 job per 512 MB RAM)
	CPU_COUNT="$("$NPROC")"
	MEM_KB="$("${AWK:-awk}" '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '1048576')"
	MAX_RAM_JOBS=$(( MEM_KB / 524288 ))
	[ "$MAX_RAM_JOBS" -ge 1 ] || MAX_RAM_JOBS=1

	if [ "$CPU_COUNT" -le "$MAX_RAM_JOBS" ]; then
		BUILD_JOBS="$CPU_COUNT"
	else
		BUILD_JOBS="$MAX_RAM_JOBS"
	fi
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
	[ ! -d "$RELEASE_DIR" ] || die "Existing release directory: $RELEASE_DIR"
}

# ==================================================
# Acquire source tarball and verify SHA-256
# ==================================================

driver_acquire_software() {
	ARCHIVE="postgresql-${RESOLVED_PG_FULL}.tar.gz"
	BASE_URL=$("${PRINTF:-printf}" "%s://%s/pub/source/v%s" "$PG_SCHEME" "$FTP_HOST" "$RESOLVED_PG_FULL")
	WORK_DIR="${TMP:-/tmp}"

	if [ -n "${LOCAL_TARBALL_PATH:-}" ]; then
		[ -f "$LOCAL_TARBALL_PATH" ] || die "Specified source tarball not found: $LOCAL_TARBALL_PATH"
		"${CP:-cp}" "$LOCAL_TARBALL_PATH" "${WORK_DIR}/${ARCHIVE}"
		return 0
	fi

	log "Downloading ${ARCHIVE} and SHA-256 manifest"
	"${WGET:-wget}" --spider -q "${BASE_URL}/${ARCHIVE}" ||
		die "Source archive not found on mirror: ${BASE_URL}/${ARCHIVE}"

	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}.sha256" "${BASE_URL}/${ARCHIVE}.sha256" ||
		die "Failed to download ${ARCHIVE}.sha256"

	EXPECTED_SHA="$("${AWK:-awk}" '{print $1; exit}' "${WORK_DIR}/${ARCHIVE}.sha256")"
	[ -n "$EXPECTED_SHA" ] || die "SHA-256 checksum not found in ${ARCHIVE}.sha256"

	"${WGET:-wget}" -q -O "${WORK_DIR}/${ARCHIVE}" "${BASE_URL}/${ARCHIVE}" ||
		die "Failed to download ${ARCHIVE}"

	"${PRINTF:-printf}" '%s  %s\n' "$EXPECTED_SHA" "${WORK_DIR}/${ARCHIVE}" | "${SHA256SUM:-sha256sum}" -c - ||
		die "SHA-256 checksum verification failed for ${ARCHIVE}"
}

# ==================================================
# Compile from source and initialize cluster
# ==================================================

driver_install_software() {
	WORK_DIR="${TMP:-/tmp}"
	SRC_DIR="${WORK_DIR}/postgresql-${RESOLVED_PG_FULL}"

	log "Extracting source archive ${ARCHIVE}"
	"${TAR:-tar}" -xzf "${WORK_DIR}/${ARCHIVE}" -C "$WORK_DIR" ||
		die "Failed to extract ${ARCHIVE}"

	[ -d "$SRC_DIR" ] || die "Extracted source directory not found: $SRC_DIR"

	"${MKDIR:-mkdir}" -p "$RELEASES"

	MANIFEST_OPTS="$(
		"${SED:-sed}" -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$PG_MANIFEST_FILE" \
			| "${GREP:-grep}" -v '^$' \
			| "${TR:-tr}" '\n' ' '
	)"
	ALL_OPTS="--prefix=${RELEASE_DIR} ${MANIFEST_OPTS} ${PG_CONFIGURE_OPTS:-}"

	log "Configuring PostgreSQL ${RESOLVED_PG_FULL} using ${PG_MANIFEST_FILE} (jobs: ${BUILD_JOBS})"
	(
		cd "$SRC_DIR"
		./configure $ALL_OPTS >/dev/null || exit 1
		"$MAKE" -j"$BUILD_JOBS" world-bin >/dev/null || exit 1
		"$MAKE" install-world-bin >/dev/null || exit 1
	) || die "PostgreSQL source compilation failed"


	"${CHOWN:-chown}" -R root:root "$RELEASE_DIR"
	"${CHMOD:-chmod}" -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
	"${LN:-ln}" -sfn "$RELEASE_DIR" "$CURRENT"

	if [ -d "${CURRENT}/lib" ]; then
		"${PRINTF:-printf}" '%s\n' "${CURRENT}/lib" > /etc/ld.so.conf.d/postgresql.conf
		"$LDCONFIG"
	fi

	# Link client and server binaries into standard system paths
	for BIN in psql pg_isready pg_dump pg_dumpall pg_restore createdb dropdb createuser dropuser; do
		[ -x "${CURRENT}/bin/${BIN}" ] && "${LN:-ln}" -sf "${CURRENT}/bin/${BIN}" "/usr/bin/${BIN}"
	done

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		return 0
	fi

	for SBIN in postgres pg_ctl initdb pg_basebackup pg_rewind; do
		[ -x "${CURRENT}/bin/${SBIN}" ] && "${LN:-ln}" -sf "${CURRENT}/bin/${SBIN}" "/usr/sbin/${SBIN}"
	done

	# Ensure postgres system user and group exist
	"$GETENT" group "$PG_USER" >/dev/null 2>&1 || "$GROUPADD" --system "$PG_USER"
	if ! "${ID:-id}" "$PG_USER" >/dev/null 2>&1; then
		"$USERADD" --system --gid "$PG_USER" --home-dir "$DATA_DIR" --shell /bin/sh "$PG_USER" ||
			die "Failed to create system user ${PG_USER}"
	fi

	log "Initializing PostgreSQL ${RESOLVED_PG_FULL} cluster in ${DATA_DIR}"
	"${MKDIR:-mkdir}" -p "$DATA_DIR"
	"${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "$DATA_DIR"
	"${CHMOD:-chmod}" 700 "$DATA_DIR"

	if [ ! -f "${DATA_DIR}/PG_VERSION" ]; then
		"$SU" - "$PG_USER" -c "${CURRENT}/bin/initdb -D '${DATA_DIR}'" ||
			die "Failed to initialize PostgreSQL cluster"
	fi
}
# ==================================================
# Backend configuration
# ==================================================

driver_configure_backend() {
	[ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

	PG_CONF="${DATA_DIR}/postgresql.conf"
	PG_HBA="${DATA_DIR}/pg_hba.conf"

	[ -f "$PG_CONF" ] || die "PostgreSQL configuration not found: $PG_CONF"

	"${SED:-sed}" -i "s/^#\?listen_addresses.*/listen_addresses = '${BIND_ADDRESS}'/" "$PG_CONF"
	"${SED:-sed}" -i "s/^#\?port.*/port = ${PG_PORT}/" "$PG_CONF"
	"${SED:-sed}" -i "s/^#\?password_encryption.*/password_encryption = scram-sha-256/" "$PG_CONF"

	if [ -f "$PG_HBA" ] && [ "$BIND_ADDRESS" != "127.0.0.1" ]; then
		if ! "${GREP:-grep}" -q '10\.0\.0\.0/8' "$PG_HBA"; then
			"${PRINTF:-printf}" 'host    all             all             10.0.0.0/8              scram-sha-256\n' >> "$PG_HBA"
		fi
	fi
}

# ==================================================
# Service registration
# ==================================================

driver_register_services() {
	[ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

	log "Registering systemd service '${SERVICE_NAME}'"
	DOC_URL=$("${PRINTF:-printf}" "%s://%s/docs/%s/" "$PG_SCHEME" "$DOCS_HOST" "$RESOLVED_PG_MAJOR")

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

