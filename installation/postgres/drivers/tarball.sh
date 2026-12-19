#!/bin/sh

set -eu

if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

fi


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
if [ "$(id -u)" -ne 0 ]; then
    printf "Error: This script must be run as root.\n" >&2
    exit 1
fi

# 1. Install Debian preconditions
printf "Installing system dependencies...\n"
apt-get update -qq
apt-get install -y -qq libreadline-dev acl wget ca-certificates coreutils >/dev/null

# 2. Scrape exact tarball URL and verify SHA-256 if no local tarball was passed
if [ -z "$TARBALL_PATH" ]; then
    ARCH=$(uname -m)
    case "$ARCH" in
        x86_64|aarch64) ;;
        *)
            printf "Error: Unsupported architecture: %s\n" "$ARCH" >&2
            exit 1
            ;;
    esac

    SSL_RAW=$(openssl version | awk '{print $2}')
    case "$SSL_RAW" in
        1.*)   SSL_TAG="ssl1.1" ;;
        3.5.*) SSL_TAG="ssl3.5" ;;
        3.*)   SSL_TAG="ssl3" ;;
        *)
            printf "Error: Unsupported OpenSSL version: %s\n" "$SSL_RAW" >&2
            exit 1
            ;;
    esac

    SCHEME="https"
    DOCS_HOST="docs.percona.com"
    TARBALL_PAGE=$(printf "%s://%s/postgresql/%s/tarball.html" "$SCHEME" "$DOCS_HOST" "$PG_MAJOR")

    printf "Fetching latest tarball link from Percona docs...\n"
    DOWNLOAD_URL=$(wget -qO- "$TARBALL_PAGE" \
        | tr '"' '\n' \
        | grep -E "^${SCHEME}://downloads\.percona\.com/.*percona-postgresql-${PG_MAJOR}\.[0-9]+-${SSL_TAG}-linux-${ARCH}\.tar\.gz$" \
        | head -n 1)

    if [ -z "$DOWNLOAD_URL" ]; then
        printf "Error: Could not find matching tarball link for %s / %s on docs page.\n" "$SSL_TAG" "$ARCH" >&2
        exit 1
    fi

    TARBALL_NAME=$(basename "$DOWNLOAD_URL")
    TARBALL_PATH="/tmp/${TARBALL_NAME}"
    SHA_URL="${DOWNLOAD_URL}.sha256"
    SHA_PATH="/tmp/${TARBALL_NAME}.sha256"

    printf "Downloading %s...\n" "$TARBALL_NAME"
    wget -q --show-progress -O "$TARBALL_PATH" "$DOWNLOAD_URL"

    # 3. Verify SHA-256 checksum
    printf "Verifying SHA-256 checksum...\n"
    if wget -q -O "$SHA_PATH" "$SHA_URL"; then
        EXPECTED_SHA=$(awk '{print $1}' "$SHA_PATH")
        ACTUAL_SHA=$(sha256sum "$TARBALL_PATH" | awk '{print $1}')
        if [ -z "$EXPECTED_SHA" ] || [ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]; then
            printf "Error: SHA-256 checksum mismatch!\nExpected: %s\nActual:   %s\n" "$EXPECTED_SHA" "$ACTUAL_SHA" >&2
            exit 1
        fi
        printf "Checksum verified (%s).\n" "$ACTUAL_SHA"
    else
        printf "Warning: Remote .sha256 file unavailable at %s; skipping checksum verification.\n" "$SHA_URL" >&2
    fi
fi

if [ ! -f "$TARBALL_PATH" ]; then
    printf "Error: Tarball not found at %s\n" "$TARBALL_PATH" >&2
    exit 1
fi

# 4. Create the Postgres system user if it does not exist
if ! id "$PG_USER" >/dev/null 2>&1; then
    printf "Creating system user '%s'...\n" "$PG_USER"
    useradd -m -s /bin/sh "$PG_USER"
fi

# 5. Extract tarball and place runtime modules in /opt
printf "Extracting binaries to %s...\n" "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
tar -xzf "$TARBALL_PATH" -C "$INSTALL_DIR"
chown -R "${PG_USER}:${PG_USER}" "$INSTALL_DIR"

# Percona expects Perl, Python3, and Tcl modules directly under /opt
for mod in percona-perl percona-python3 percona-tcl; do
    if [ -d "${INSTALL_DIR}/${mod}" ] && [ "$INSTALL_DIR" != "/opt" ]; then
        rm -rf "/opt/${mod}"
        cp -r "${INSTALL_DIR}/${mod}" /opt/
    fi
done

PG_BIN="${INSTALL_DIR}/percona-postgresql${PG_MAJOR}/bin"

# 6. Export binaries system-wide via /etc/profile.d
cat <<EOF > /etc/profile.d/percona-pg.sh
export PATH="${PG_BIN}:${INSTALL_DIR}/percona-pgbackrest/bin:${INSTALL_DIR}/percona-pgbouncer/bin:${INSTALL_DIR}/percona-patroni/bin:${INSTALL_DIR}/percona-pgpool-II/bin:${INSTALL_DIR}/percona-haproxy/sbin:${INSTALL_DIR}/percona-pgbadger:${INSTALL_DIR}/percona-etcd/bin:/opt/percona-perl/bin:/opt/percona-tcl/bin:/opt/percona-python3/bin:\$PATH"
EOF
chmod 644 /etc/profile.d/percona-pg.sh

# 7. Initialize the PostgreSQL cluster
printf "Initializing database cluster in %s...\n" "$DATA_DIR"
mkdir -p "$DATA_DIR"
chown -R "${PG_USER}:${PG_USER}" "$DATA_DIR"
chmod 700 "$DATA_DIR"

su - "$PG_USER" -c "${PG_BIN}/initdb -D '${DATA_DIR}'"

# 8. Configure postgresql.conf and pg_hba.conf for network access
printf "Configuring network access...\n"
PG_CONF="${DATA_DIR}/postgresql.conf"
HBA_CONF="${DATA_DIR}/pg_hba.conf"

if grep -q "^#\?listen_addresses" "$PG_CONF"; then
    sed -i "s|^#\?listen_addresses *=.*|listen_addresses = '${LISTEN_ADDRESSES}'|" "$PG_CONF"
else
    printf "listen_addresses = '%s'\n" "$LISTEN_ADDRESSES" >> "$PG_CONF"
fi

if [ -n "$REMOTE_CIDR" ]; then
    printf "host    all             all             %s            scram-sha-256\n" "$REMOTE_CIDR" >> "$HBA_CONF"
fi

# 9. Create and enable the systemd service unit
printf "Configuring systemd service '%s'...\n" "$SERVICE_NAME"
DOC_URL=$(printf "%s://%s/postgresql/%s/" "https" "docs.percona.com" "$PG_MAJOR")

cat <<EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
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

chmod 644 "/etc/systemd/system/${SERVICE_NAME}.service"
systemctl daemon-reload
systemctl enable --now "${SERVICE_NAME}.service"

printf "\nInstallation complete. Service status:\n"
systemctl --no-pager status "${SERVICE_NAME}.service"
