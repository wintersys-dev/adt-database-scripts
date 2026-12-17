#!/bin/sh
set -eu

# --------------------------------------------------
# Configuration
# --------------------------------------------------

MARIADB_VERSION="${MARIADB_VERSION:-11.8.10}"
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

# --------------------------------------------------
# Root and platform checks
# --------------------------------------------------

if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: Run as root." >&2
    exit 1
fi

case "$ARCH" in
    x86_64|aarch64) ;;
    *)
        echo "Unsupported architecture: $ARCH" >&2
        exit 1
        ;;
esac

for CMD in wget tar sha256sum systemctl ldd grep awk find getent; do
    if ! command -v "$CMD" >/dev/null 2>&1; then
        echo "Missing dependency: $CMD" >&2
        exit 1
    fi
done

# --------------------------------------------------
# Protect existing installations
# --------------------------------------------------

if [ -e "$CURRENT" ] || [ -L "$CURRENT" ]; then
    echo "ERROR: MariaDB installation already exists." >&2
    exit 1
fi

if [ -e "$UNIT" ] ||
   [ -e "/lib/systemd/system/mariadb.service" ] ||
   [ -e "/usr/lib/systemd/system/mariadb.service" ]; then
    echo "ERROR: Existing MariaDB systemd service found." >&2
    echo "Migrate or remove the existing installation first." >&2
    exit 1
fi

for PATHNAME in \
    /usr/sbin/mariadbd \
    /usr/sbin/mysqld \
    /usr/bin/mariadb \
    /usr/bin/mysql \
    /usr/bin/mariadb-admin \
    /usr/bin/mariadb-dump \
    /usr/bin/mysqladmin \
    /usr/bin/mysqldump
do
    if [ -e "$PATHNAME" ] || [ -L "$PATHNAME" ]; then
        echo "ERROR: Existing executable: $PATHNAME" >&2
        exit 1
    fi
done

if [ -d "$DATADIR" ] &&
   [ -n "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
    echo "ERROR: Database directory is not empty." >&2
    exit 1
fi

if [ -e "$CONFIGDIR/my.cnf" ] || [ -L "$CONFIGDIR/my.cnf" ]; then
    echo "ERROR: Existing MariaDB configuration found." >&2
    exit 1
fi

# --------------------------------------------------
# Temporary directory
# --------------------------------------------------

mkdir -p "$TMP" "$RELEASES"

cleanup() {
    rm -rf "$TMP"
}

trap cleanup 0
trap 'exit 1' HUP INT TERM

# --------------------------------------------------
# Download official checksum manifest
# --------------------------------------------------

echo "Retrieving MariaDB checksums..."

wget -q -O "$TMP/sha256sums.txt" \
    "$URL/sha256sums.txt"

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
) || {
    echo "ERROR: Could not identify unique SHA256 checksum." >&2
    exit 1
}

case "$MARIADB_SHA256" in
    *[!0123456789abcdefABCDEF]*)
        echo "ERROR: Invalid checksum." >&2
        exit 1
        ;;
esac

if [ "${#MARIADB_SHA256}" -ne 64 ]; then
    echo "ERROR: Invalid checksum length." >&2
    exit 1
fi

# --------------------------------------------------
# Download and verify archive
# --------------------------------------------------

echo "Downloading MariaDB $MARIADB_VERSION..."

wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE"

echo "Verifying archive..."

printf '%s  %s\n' \
    "$MARIADB_SHA256" \
    "$TMP/$ARCHIVE" |
    sha256sum -c -

# --------------------------------------------------
# Extract
# --------------------------------------------------

echo "Extracting MariaDB..."

tar -xzf "$TMP/$ARCHIVE" -C "$RELEASES"

if [ ! -x "$RELEASE_DIR/bin/mariadbd" ]; then
    echo "ERROR: MariaDB server executable missing." >&2
    exit 1
fi

# Check shared libraries
if ldd "$RELEASE_DIR/bin/mariadbd" 2>&1 |
    grep 'not found' >/dev/null; then
    echo "ERROR: Missing shared libraries." >&2
    ldd "$RELEASE_DIR/bin/mariadbd" >&2
    exit 1
fi

# --------------------------------------------------
# Create mysql user and group
# --------------------------------------------------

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

if [ "$(id -gn mysql)" != "mysql" ]; then
    echo "ERROR: mysql primary group is incorrect." >&2
    exit 1
fi

# --------------------------------------------------
# Install versioned binaries
# --------------------------------------------------

chown -R root:root "$RELEASE_DIR"
chmod -R go-w "$RELEASE_DIR"

ln -s "$RELEASE_DIR" "$CURRENT"

# --------------------------------------------------
# Create Debian-compatible directories
# --------------------------------------------------

mkdir -p \
    "$DATADIR" \
    "$LOGDIR" \
    "$CONFIGDIR/conf.d" \
    "$CONFIGDIR/mariadb.conf.d"

chown mysql:mysql "$DATADIR" "$LOGDIR"

chmod 750 "$DATADIR" "$LOGDIR"

# --------------------------------------------------
# Create MariaDB configuration
# --------------------------------------------------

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
bind-address=127.0.0.1

log-error=$LOGDIR/error.log

character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci

symbolic-links=0

!includedir $CONFIGDIR/conf.d/
!includedir $CONFIGDIR/mariadb.conf.d/
EOF

chmod 644 "$CONFIGDIR/my.cnf"

# --------------------------------------------------
# Initialise database
# --------------------------------------------------

echo "Initialising database..."

"$CURRENT/scripts/mariadb-install-db" \
    --no-defaults \
    --user=mysql \
    --basedir="$CURRENT" \
    --datadir="$DATADIR" \
    --auth-root-authentication-method=socket \
    --skip-test-db

# --------------------------------------------------
# Create Debian-compatible executable paths
# --------------------------------------------------

ln -s "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
ln -s "$CURRENT/bin/mariadbd" /usr/sbin/mysqld

ln -s "$CURRENT/bin/mariadb" /usr/bin/mariadb
ln -s /usr/bin/mariadb /usr/bin/mysql

ln -s "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
ln -s /usr/bin/mariadb-admin /usr/bin/mysqladmin

ln -s "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
ln -s /usr/bin/mariadb-dump /usr/bin/mysqldump

ln -s "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

# --------------------------------------------------
# Create standard systemd service
# --------------------------------------------------

cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB database server
After=network.target

[Service]
Type=simple

User=mysql
Group=mysql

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

# --------------------------------------------------
# Start MariaDB
# --------------------------------------------------

echo "Starting MariaDB..."

systemctl daemon-reload
systemctl enable --now mariadb.service

# --------------------------------------------------
# Verify installation
# --------------------------------------------------

if ! systemctl is-active --quiet mariadb.service; then
    echo "ERROR: MariaDB failed to start." >&2
    journalctl -u mariadb.service -n 50 --no-pager >&2
    exit 1
fi

if ! /usr/bin/mariadb-admin \
    --no-defaults \
    --protocol=socket \
    --socket=/run/mysqld/mysqld.sock \
    ping; then

    echo "ERROR: MariaDB socket verification failed." >&2
    journalctl -u mariadb.service -n 50 --no-pager >&2
    exit 1
fi

echo ""
echo "======================================"
echo "MariaDB installation successful"
echo "======================================"

mariadbd --version

echo ""
echo "Service: mariadb.service"
echo "Server:  /usr/sbin/mariadbd"
echo "Client:  /usr/bin/mariadb"
echo "Config:  /etc/mysql/my.cnf"
echo "Data:    /var/lib/mysql"
echo "Socket:  /run/mysqld/mysqld.sock"
echo "Logs:    /var/log/mysql"
echo ""
echo "MariaDB is ready."
