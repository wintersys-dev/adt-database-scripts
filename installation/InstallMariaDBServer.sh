#!/bin/sh
set -eu

# ==================================================
# MariaDB binary installer for Debian / Ubuntu
# ==================================================

MARIADB_VERSION="${MARIADB_VERSION:-11.8.10}"
BIND_ADDRESS="${BIND_ADDRESS:-127.0.0.1}"

ARCH="$(uname -m)"

BASE="/opt/mariadb"
RELEASES="$BASE/releases"

RELEASE_NAME="mariadb-${MARIADB_VERSION}-linux-systemd-${ARCH}"
RELEASE_DIR="$RELEASES/$RELEASE_NAME"
CURRENT="$BASE/current"

DATADIR="/var/lib/mysql"
LOGDIR="/var/log/mysql"
CONFIGDIR="/etc/mysql"

ARCHIVE="${RELEASE_NAME}.tar.gz"

URL="https://archive.mariadb.org/mariadb-${MARIADB_VERSION}/bintar-linux-systemd-${ARCH}"

UNIT="/etc/systemd/system/mariadb.service"

TMP="/tmp/mariadb-install-$$"

# ==================================================
# Helpers
# ==================================================

die() {
    echo "ERROR: $*" >&2
    exit 1
}

log() {
    echo ""
    echo "==> $*"
}

cleanup() {
    rm -rf "$TMP"
}

trap cleanup 0
trap 'exit 1' HUP INT TERM

# ==================================================
# Root and platform checks
# ==================================================

[ "$(id -u)" -eq 0 ] || die "Run as root."

case "$ARCH" in
    x86_64|aarch64) ;;
    *) die "Unsupported architecture: $ARCH" ;;
esac

for CMD in \
    wget tar sha256sum systemctl ldd grep awk find \
    getent id groupadd useradd mkdir chown chmod \
    ln readlink
do
    command -v "$CMD" >/dev/null 2>&1 ||
        die "Missing required command: $CMD"
done

# ==================================================
# Check for conflicting installations
# ==================================================

[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] ||
    die "Existing installation found: $CURRENT"

[ ! -e "$UNIT" ] ||
    die "Existing MariaDB service found: $UNIT"

for SERVICE_FILE in \
    /lib/systemd/system/mariadb.service \
    /usr/lib/systemd/system/mariadb.service
do
    [ ! -e "$SERVICE_FILE" ] ||
        die "Existing packaged MariaDB service: $SERVICE_FILE"
done

for PATHNAME in \
    /usr/sbin/mariadbd \
    /usr/sbin/mysqld \
    /usr/bin/mariadb \
    /usr/bin/mysql \
    /usr/bin/mariadb-admin \
    /usr/bin/mysqladmin \
    /usr/bin/mariadb-dump \
    /usr/bin/mysqldump \
    /usr/bin/mariadb-check
do
    [ ! -e "$PATHNAME" ] && [ ! -L "$PATHNAME" ] ||
        die "Existing executable: $PATHNAME"
done

[ ! -e "$CONFIGDIR/my.cnf" ] &&
[ ! -L "$CONFIGDIR/my.cnf" ] ||
    die "Existing MariaDB configuration found."

if [ -d "$DATADIR" ]; then
    [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
        die "Database directory is not empty: $DATADIR"
fi

# ==================================================
# Prepare temporary directory
# ==================================================

mkdir -p "$TMP" "$RELEASES"

# ==================================================
# Create and verify mysql system account
# ==================================================

log "Checking mysql system account"

if ! getent group mysql >/dev/null 2>&1; then
    groupadd --system mysql
fi

if ! id mysql >/dev/null 2>&1; then
    useradd --system \
        --gid mysql \
        --home-dir /nonexistent \
        --shell /usr/sbin/nologin \
        mysql
fi

id mysql >/dev/null 2>&1 ||
    die "Failed to create mysql user."

getent group mysql >/dev/null 2>&1 ||
    die "Failed to create mysql group."

MYSQL_GROUP="$(id -gn mysql)"

[ "$MYSQL_GROUP" = "mysql" ] ||
    die "mysql user does not have mysql as its primary group."

log "Verified mysql account"

id mysql

# ==================================================
# Download official checksum manifest
# ==================================================

log "Downloading MariaDB checksum manifest"

wget -q -O "$TMP/sha256sums.txt" \
    "$URL/sha256sums.txt" ||
    die "Failed to download checksum manifest."

MARIADB_SHA256=$(
    awk -v file="$ARCHIVE" '
        {
            name=$2
            sub(/^\*/, "", name)
            sub(/^.*\//, "", name)

            if (name == file) {
                print $1
                count++
            }
        }
        END {
            if (count != 1) exit 1
        }
    ' "$TMP/sha256sums.txt"
) || die "Could not find a unique SHA256 checksum."

case "$MARIADB_SHA256" in
    *[!0123456789abcdefABCDEF]*)
        die "Invalid SHA256 checksum."
        ;;
esac

[ "${#MARIADB_SHA256}" -eq 64 ] ||
    die "Invalid SHA256 length."

# ==================================================
# Download and verify archive
# ==================================================

log "Downloading MariaDB $MARIADB_VERSION"

wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" ||
    die "MariaDB download failed."

log "Verifying SHA256"

printf '%s  %s\n' \
    "$MARIADB_SHA256" \
    "$TMP/$ARCHIVE" |
    sha256sum -c - ||
    die "MariaDB checksum verification failed."

# ==================================================
# Extract binaries
# ==================================================

log "Extracting MariaDB"

tar -xzf "$TMP/$ARCHIVE" -C "$RELEASES" ||
    die "MariaDB extraction failed."

[ -x "$RELEASE_DIR/bin/mariadbd" ] ||
    die "MariaDB server binary not found."

[ -x "$RELEASE_DIR/scripts/mariadb-install-db" ] ||
    die "MariaDB installation script not found."

# Check shared libraries
if ldd "$RELEASE_DIR/bin/mariadbd" 2>&1 |
    grep 'not found' >/dev/null
then
    ldd "$RELEASE_DIR/bin/mariadbd" >&2
    die "MariaDB has missing shared libraries."
fi

chown -R root:root "$RELEASE_DIR"
chmod -R go-w "$RELEASE_DIR"

ln -s "$RELEASE_DIR" "$CURRENT"

# ==================================================
# Create Debian-compatible directories
# ==================================================

log "Creating filesystem layout"

mkdir -p \
    "$DATADIR" \
    "$LOGDIR" \
    "$CONFIGDIR/conf.d" \
    "$CONFIGDIR/mariadb.conf.d"

chown mysql:mysql "$DATADIR" "$LOGDIR"

chmod 750 "$DATADIR" "$LOGDIR"

# Do not manually create /run/mysqld here.
# systemd creates RuntimeDirectory before starting
# the service as the mysql user.

# ==================================================
# Create MariaDB configuration
# ==================================================

log "Creating MariaDB configuration"

cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
socket=/run/mysqld/mysqld.sock

[client-server]
socket=/run/mysqld/mysqld.sock

[mysqld]
user=mysql
basedir=$CURRENT
datadir=$DATADIR

socket=/run/mysqld/mysqld.sock
pid-file=/run/mysqld/mysqld.pid

port=3306
bind-address=$BIND_ADDRESS

log-error=$LOGDIR/error.log

character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci

symbolic-links=0

!includedir $CONFIGDIR/conf.d/
!includedir $CONFIGDIR/mariadb.conf.d/
EOF

chmod 644 "$CONFIGDIR/my.cnf"

# ==================================================
# Initialise database
# ==================================================

log "Initialising MariaDB database"

"$CURRENT/scripts/mariadb-install-db" \
    --no-defaults \
    --user=mysql \
    --basedir="$CURRENT" \
    --datadir="$DATADIR" \
    --auth-root-authentication-method=socket \
    --skip-test-db ||
    die "Database initialisation failed."

# ==================================================
# Install compatibility executables
# ==================================================

log "Installing executable symlinks"

ln -s "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
ln -s "$CURRENT/bin/mariadbd" /usr/sbin/mysqld

ln -s "$CURRENT/bin/mariadb" /usr/bin/mariadb
ln -s /usr/bin/mariadb /usr/bin/mysql

ln -s "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
ln -s /usr/bin/mariadb-admin /usr/bin/mysqladmin

ln -s "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
ln -s /usr/bin/mariadb-dump /usr/bin/mysqldump

ln -s "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

# ==================================================
# Create systemd service
# ==================================================

log "Creating systemd service"

cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB database server
After=network.target

[Service]
Type=simple

User=mysql
Group=mysql

# systemd creates this directory as root
# before switching to the mysql user.
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755

ExecStart=/usr/sbin/mariadbd --defaults-file=/etc/mysql/my.cnf

Restart=on-failure
RestartSec=5

LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

chmod 644 "$UNIT"

# ==================================================
# Start MariaDB
# ==================================================

log "Registering MariaDB service"

systemctl daemon-reload

systemctl enable mariadb.service ||
    die "Failed to enable MariaDB service."

log "Starting MariaDB"

if ! systemctl start mariadb.service; then
    journalctl -u mariadb.service -n 50 --no-pager >&2
    die "MariaDB failed to start."
fi

# ==================================================
# Wait for MariaDB socket
# ==================================================

log "Waiting for MariaDB readiness"

ATTEMPTS=30
READY=0

while [ "$ATTEMPTS" -gt 0 ]; do

    if /usr/bin/mariadb-admin \
        --no-defaults \
        --protocol=socket \
        --socket=/run/mysqld/mysqld.sock \
        ping >/dev/null 2>&1
    then
        READY=1
        break
    fi

    if ! systemctl is-active --quiet mariadb.service; then
        journalctl -u mariadb.service -n 50 --no-pager >&2

        if [ -f "$LOGDIR/error.log" ]; then
            cat "$LOGDIR/error.log" >&2
        fi

        die "MariaDB stopped during startup."
    fi

    ATTEMPTS=$((ATTEMPTS - 1))
    sleep 1
done

[ "$READY" -eq 1 ] || {
    journalctl -u mariadb.service -n 50 --no-pager >&2

    if [ -f "$LOGDIR/error.log" ]; then
        cat "$LOGDIR/error.log" >&2
    fi

    die "MariaDB did not become ready within 30 seconds."
}

# ==================================================
# Final verification
# ==================================================

log "Verifying installation"

systemctl is-active --quiet mariadb.service ||
    die "MariaDB service is not active."

/usr/bin/mariadb-admin \
    --no-defaults \
    --protocol=socket \
    --socket=/run/mysqld/mysqld.sock \
    ping ||
    die "MariaDB socket verification failed."

echo ""
echo "=========================================="
echo " MariaDB installation successful"
echo "=========================================="

mariadbd --version

echo ""
echo "Service:     mariadb.service"
echo "Server:      /usr/sbin/mariadbd"
echo "Client:      /usr/bin/mariadb"
echo "Config:      /etc/mysql/my.cnf"
echo "Data:        /var/lib/mysql"
echo "Socket:      /run/mysqld/mysqld.sock"
echo "Logs:        /var/log/mysql"
echo "Binaries:    $CURRENT"
echo "SHA256:      $MARIADB_SHA256"
echo ""
echo "MariaDB is ready."
