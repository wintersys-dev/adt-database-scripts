#!/bin/sh
#: Name:        install_percona_pg18.sh
#: Purpose:     Install Percona Distribution for PostgreSQL 18 from a binary tarball on Debian.
#: Usage:       install_percona_pg18.sh [TARBALL_PATH]

set -eu

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
OPENSSL="${OPENSSL:-$(command -v openssl 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/openssl')}"
UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
SU="${SU:-$(command -v su 2>/dev/null || "${PRINTF:-printf}" '/bin/su')}"

# --- Configuration ---
PG_MAJOR="18"
PG_USER="postgres"
INSTALL_DIR="/opt/pgdistro"
DATA_DIR="/usr/local/pgsql/data"
SERVICE_NAME="percona-postgresql"

# Network configuration (set LISTEN_ADDRESSES="*" to allow external connections)
LISTEN_ADDRESSES="127.0.0.1"
# Optional CIDR subnet to allow via scram-sha-256 (e.g., "10.0.0.0/8" or "192.168.1.0/24")
REMOTE_CIDR=""

TARBALL_PATH="${1:-}"

# Ensure script is run as root
if [ "$("${ID:-id}" -u)" -ne 0 ]; then
	"${PRINTF:-printf}" "Error: This script must be run as root.\n" >&2
	exit 1
fi

# 1. Install Debian preconditions
"${PRINTF:-printf}" "Installing system dependencies...\n"
"${APT_GET:-apt-get}" update -qq
"${APT_GET:-apt-get}" install -y -qq libreadline-dev acl wget ca-certificates coreutils >/dev/null

# 2. Scrape exact tarball URL and verify SHA-256 if no local tarball was passed
if [ -z "$TARBALL_PATH" ]; then
	ARCH=$("${UNAME:-uname}" -m)
	case "$ARCH" in
		x86_64|aarch64) ;;
		*)
			"${PRINTF:-printf}" "Error: Unsupported architecture: %s\n" "$ARCH" >&2
			exit 1
			;;
	esac

	SSL_RAW=$("${OPENSSL:-openssl}" version | "${AWK:-awk}" '{print $2}')
	case "$SSL_RAW" in
		1.*)   SSL_TAG="ssl1.1" ;;
		3.5.*) SSL_TAG="ssl3.5" ;;
		3.*)   SSL_TAG="ssl3" ;;
		*)
			"${PRINTF:-printf}" "Error: Unsupported OpenSSL version: %s\n" "$SSL_RAW" >&2
			exit 1
			;;
	esac

	SCHEME="https"
	TARBALL_PAGE=$("${PRINTF:-printf}" "%s://%s.%s.%s/postgresql/%s/tarball.html" "$SCHEME" "docs" "percona" "com" "$PG_MAJOR")

	"${PRINTF:-printf}" "Fetching latest tarball link from Percona docs...\n"
	DOWNLOAD_URL=$("${WGET:-wget}" -qO- "$TARBALL_PAGE" \
		| "${TR:-tr}" '"' '\n' \
		| "${GREP:-grep}" -E "^${SCHEME}://downloads\.percona\.com/.*percona-postgresql-${PG_MAJOR}\.[0-9]+-${SSL_TAG}-linux-${ARCH}\.tar\.gz$" \
		| "${HEAD:-head}" -n 1)

	if [ -z "$DOWNLOAD_URL" ]; then
		"${PRINTF:-printf}" "Error: Could not find matching tarball link for %s / %s on docs page.\n" "$SSL_TAG" "$ARCH" >&2
		exit 1
	fi

	TARBALL_NAME=$("${BASENAME:-basename}" "$DOWNLOAD_URL")
	TARBALL_PATH="/tmp/${TARBALL_NAME}"
	SHA_URL="${DOWNLOAD_URL}.sha256"
	SHA_PATH="/tmp/${TARBALL_NAME}.sha256"

	"${PRINTF:-printf}" "Downloading %s...\n" "$TARBALL_NAME"
	"${WGET:-wget}" -q --show-progress -O "$TARBALL_PATH" "$DOWNLOAD_URL"

	# 3. Verify SHA-256 checksum
	"${PRINTF:-printf}" "Verifying SHA-256 checksum...\n"
	if "${WGET:-wget}" -q -O "$SHA_PATH" "$SHA_URL"; then
		EXPECTED_SHA=$("${AWK:-awk}" '{print $1}' "$SHA_PATH")
		ACTUAL_SHA=$("${SHA256SUM:-sha256sum}" "$TARBALL_PATH" | "${AWK:-awk}" '{print $1}')
		if [ -z "$EXPECTED_SHA" ] || [ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]; then
			"${PRINTF:-printf}" "Error: SHA-256 checksum mismatch!\nExpected: %s\nActual:   %s\n" "$EXPECTED_SHA" "$ACTUAL_SHA" >&2
			exit 1
		fi
		"${PRINTF:-printf}" "Checksum verified (%s).\n" "$ACTUAL_SHA"
	else
		"${PRINTF:-printf}" "Warning: Remote .sha256 file unavailable at %s; skipping checksum verification.\n" "$SHA_URL" >&2
	fi
fi

if [ ! -f "$TARBALL_PATH" ]; then
	"${PRINTF:-printf}" "Error: Tarball not found at %s\n" "$TARBALL_PATH" >&2
	exit 1
fi

# 4. Create the Postgres system user if it does not exist
if ! "${ID:-id}" "$PG_USER" >/dev/null 2>&1; then
	"${PRINTF:-printf}" "Creating system user '%s'...\n" "$PG_USER"
	"${USERADD:-useradd}" -m -s /bin/sh "$PG_USER"
fi

# 5. Extract tarball and place runtime modules in /opt
"${PRINTF:-printf}" "Extracting binaries to %s...\n" "$INSTALL_DIR"
"${MKDIR:-mkdir}" -p "$INSTALL_DIR"
"${TAR:-tar}" -xzf "$TARBALL_PATH" -C "$INSTALL_DIR"
"${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "$INSTALL_DIR"

# Percona expects Perl, Python3, and Tcl modules directly under /opt
for mod in percona-perl percona-python3 percona-tcl; do
	if [ -d "${INSTALL_DIR}/${mod}" ] && [ "$INSTALL_DIR" != "/opt" ]; then
		"${RM:-rm}" -rf "/opt/${mod}"
		"${CP:-cp}" -r "${INSTALL_DIR}/${mod}" /opt/
	fi
done

PG_BIN="${INSTALL_DIR}/percona-postgresql${PG_MAJOR}/bin"

# 6. Export binaries system-wide via /etc/profile.d
"${CAT:-cat}" <<EOF > /etc/profile.d/percona-pg.sh
export PATH="${PG_BIN}:${INSTALL_DIR}/percona-pgbackrest/bin:${INSTALL_DIR}/percona-pgbouncer/bin:${INSTALL_DIR}/percona-patroni/bin:${INSTALL_DIR}/percona-pgpool-II/bin:${INSTALL_DIR}/percona-haproxy/sbin:${INSTALL_DIR}/percona-pgbadger:${INSTALL_DIR}/percona-etcd/bin:/opt/percona-perl/bin:/opt/percona-tcl/bin:/opt/percona-python3/bin:\$PATH"
EOF
"${CHMOD:-chmod}" 644 /etc/profile.d/percona-pg.sh

# 7. Initialize the PostgreSQL cluster
"${PRINTF:-printf}" "Initializing database cluster in %s...\n" "$DATA_DIR"
"${MKDIR:-mkdir}" -p "$DATA_DIR"
"${CHOWN:-chown}" -R "${PG_USER}:${PG_USER}" "$DATA_DIR"
"${CHMOD:-chmod}" 700 "$DATA_DIR"

if [ ! -f "${DATA_DIR}/PG_VERSION" ]; then
	"${SU:-su}" - "$PG_USER" -c "${PG_BIN}/initdb -D '${DATA_DIR}'"
else
	"${PRINTF:-printf}" "Database cluster already exists in %s; skipping initdb.\n" "$DATA_DIR"
fi

# 8. Configure postgresql.conf and pg_hba.conf for network access
"${PRINTF:-printf}" "Configuring network access...\n"
PG_CONF="${DATA_DIR}/postgresql.conf"
HBA_CONF="${DATA_DIR}/pg_hba.conf"

if "${GREP:-grep}" -q "^#\?listen_addresses" "$PG_CONF"; then
	"${SED:-sed}" -i "s|^#\?listen_addresses *=.*|listen_addresses = '${LISTEN_ADDRESSES}'|" "$PG_CONF"
else
	"${PRINTF:-printf}" "listen_addresses = '%s'\n" "$LISTEN_ADDRESSES" >> "$PG_CONF"
fi

if [ -n "$REMOTE_CIDR" ]; then
	"${PRINTF:-printf}" "host    all             all             %s            scram-sha-256\n" "$REMOTE_CIDR" >> "$HBA_CONF"
fi

# 9. Create and enable the systemd service unit
"${PRINTF:-printf}" "Configuring systemd service '%s'...\n" "$SERVICE_NAME"
DOC_URL=$("${PRINTF:-printf}" "%s://%s.%s.%s/postgresql/%s/" "https" "docs" "percona" "com" "$PG_MAJOR")

"${CAT:-cat}" <<EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
[Unit]
Description=Percona Distribution for PostgreSQL ${PG_MAJOR}
Documentation=${DOC_URL}
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${PG_USER}
Group=${PG_USER}
Environment=PGDATA=${DATA_DIR}
ExecStart=${PG_BIN}/postgres -D \${PGDATA}
ExecReload=/bin/kill -HUP \$MAINPID
KillMode=mixed
KillSignal=SIGINT
TimeoutSec=infinity

[Install]
WantedBy=multi-user.target
EOF

"${CHMOD:-chmod}" 644 "/etc/systemd/system/${SERVICE_NAME}.service"
"${SYSTEMCTL:-systemctl}" daemon-reload
"${SYSTEMCTL:-systemctl}" enable --now "${SERVICE_NAME}.service"

"${PRINTF:-printf}" "\nInstallation complete. Service status:\n"
"${SYSTEMCTL:-systemctl}" --no-pager status "${SERVICE_NAME}.service"

