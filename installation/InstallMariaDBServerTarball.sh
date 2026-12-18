#!/bin/sh
set -eu

# ==================================================
# MariaDB binary installer for Debian / Ubuntu
# ==================================================

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0

# ==================================================
# Argument parsing
# ==================================================

usage() {
        cat <<EOF
Usage: $0 --version VERSION [OPTIONS]

Required:
  --version VERSION       MariaDB version to install

Optional:
  --port PORT             MariaDB port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  --client-only           Install MariaDB client binaries only (no server/daemon)
  -h, --help              Show help

Examples:
  $0 --version 11.8.10
  $0 --version 11.8.10 --port 3307 --bind-address 0.0.0.0
  $0 --version 11.8.10 --client-only
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || { echo "ERROR: Missing version argument." >&2; exit 1; }
            MARIADB_VERSION="$2"
            shift 2
            ;;
        --port)
            [ "$#" -ge 2 ] || { echo "ERROR: Missing port argument." >&2; exit 1; }
            MARIADB_PORT="$2"
            shift 2
            ;;
        --bind-address)
            [ "$#" -ge 2 ] || { echo "ERROR: Missing bind-address argument." >&2; exit 1; }
            BIND_ADDRESS="$2"
            shift 2
            ;;
        --client-only)
            CLIENT_ONLY=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

# ==================================================
# Validate arguments
# ==================================================

[ -n "$MARIADB_VERSION" ] || { echo "ERROR: --version is required." >&2; usage >&2; exit 1; }

case "$MARIADB_VERSION" in
        *[!0-9.]*|""|.*|*.|*..*)
                echo "ERROR: Invalid MariaDB version." >&2
                exit 1
                ;;
esac

case "$MARIADB_PORT" in
        ""|*[!0-9]*|0*)
                echo "ERROR: Invalid port." >&2
                exit 1
                ;;
esac

[ "${#MARIADB_PORT}" -le 5 ] && [ "$MARIADB_PORT" -le 65535 ] || {
        echo "ERROR: Port must be between 1 and 65535." >&2
        exit 1
}

case "$BIND_ADDRESS" in
        ""|*[!0123456789abcdefABCDEF:.]*)
                echo "ERROR: Invalid bind address." >&2
                exit 1
                ;;
esac

# ==================================================
# Root and platform checks
# ==================================================

[ "$(id -u)" -eq 0 ] || { echo "ERROR: Run as root." >&2; exit 1; }

ARCH="$(uname -m)"
case "$ARCH" in
        x86_64|aarch64) ;;
        *) echo "ERROR: Unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

REQUIRED_CMDS="wget tar sha256sum ldd grep awk find mkdir chown chmod ln"
[ "$CLIENT_ONLY" -eq 0 ] && REQUIRED_CMDS="$REQUIRED_CMDS systemctl getent id groupadd useradd sleep journalctl"

for CMD in $REQUIRED_CMDS; do
        command -v "$CMD" >/dev/null 2>&1 || {
                echo "ERROR: Missing dependency: $CMD" >&2
                exit 1
        }
done

# ==================================================
# Paths & Helpers
# ==================================================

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

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo ""; echo "==> $*"; }
cleanup() { rm -rf "$TMP"; }

trap cleanup 0
trap 'exit 1' HUP INT TERM

# ==================================================
# Check existing installations
# ==================================================

log "Checking for existing installations"

[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] ||
        die "Existing installation found: $CURRENT"

CHECK_PATHS="/usr/bin/mariadb /usr/bin/mysql /usr/bin/mariadb-admin /usr/bin/mysqladmin /usr/bin/mariadb-dump /usr/bin/mysqldump /usr/bin/mariadb-check"

if [ "$CLIENT_ONLY" -eq 0 ]; then
        [ ! -e "$UNIT" ] && [ ! -L "$UNIT" ] ||
                die "Existing MariaDB service found."

        for SERVICE_FILE in /lib/systemd/system/mariadb.service /usr/lib/systemd/system/mariadb.service; do
                [ ! -e "$SERVICE_FILE" ] ||
                        die "Existing packaged MariaDB service: $SERVICE_FILE"
        done

        CHECK_PATHS="/usr/sbin/mariadbd /usr/sbin/mysqld $CHECK_PATHS"

        if [ -d "$DATADIR" ]; then
                [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
                        die "Database directory is not empty: $DATADIR"
        fi
fi

for PATHNAME in $CHECK_PATHS; do
        [ ! -e "$PATHNAME" ] && [ ! -L "$PATHNAME" ] ||
                die "Existing executable: $PATHNAME"
done

[ ! -e "$CONFIGDIR/my.cnf" ] && [ ! -L "$CONFIGDIR/my.cnf" ] ||
        die "Existing MariaDB configuration found."

umask 077
mkdir -p "$TMP" "$RELEASES"

# ==================================================
# Create mysql system account (server mode only)
# ==================================================

if [ "$CLIENT_ONLY" -eq 0 ]; then
        log "Checking mysql system account"

        getent group mysql >/dev/null 2>&1 || groupadd --system mysql
        id mysql >/dev/null 2>&1 || useradd --system --gid mysql --home-dir /nonexistent --shell /usr/sbin/nologin mysql

        id mysql >/dev/null 2>&1 || die "Failed to create mysql user."
        getent group mysql >/dev/null 2>&1 || die "Failed to create mysql group."
        [ "$(id -gn mysql)" = "mysql" ] || die "mysql primary group is incorrect."

        log "Verified mysql account"
        id mysql
fi

# ==================================================
# Download and verify archive (S3 read-through cache)
# ==================================================

ADT_HOME=""
[ -r /home/homedir.dat ] && IFS= read -r ADT_HOME < /home/homedir.dat || true
[ -z "$ADT_HOME" ] && [ -r /home/buildhome.dat ] && IFS= read -r ADT_HOME < /home/buildhome.dat || true

DS_OPS=""
if [ -n "$ADT_HOME" ]; then
        [ -d "$ADT_HOME/providerscripts/datastore" ] && DS_OPS="$ADT_HOME/providerscripts/datastore"
        [ -z "$DS_OPS" ] && [ -d "$ADT_HOME/services/datastore/operations" ] && DS_OPS="$ADT_HOME/services/datastore/operations"
fi

CACHE_HIT=0
MARIADB_SHA256="cached-from-s3"

if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/GetFromDatastore.sh" ]; then
        log "Checking S3 software-cache for $ARCHIVE"
        "$DS_OPS/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true
        if "$DS_OPS/GetFromDatastore.sh" "software-cache" "$ARCHIVE" "$TMP" >/dev/null 2>&1 && [ -s "$TMP/$ARCHIVE" ]; then
                log "S3 cache HIT: retrieved $ARCHIVE from S3"
                CACHE_HIT=1
        fi
fi

if [ "$CACHE_HIT" -eq 0 ]; then
        log "S3 cache MISS: downloading MariaDB checksum manifest"

        wget -q -O "$TMP/sha256sums.txt" "$URL/sha256sums.txt" ||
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
        ) || die "Could not find unique SHA256 checksum."

        case "$MARIADB_SHA256" in
                *[!0123456789abcdefABCDEF]*) die "Invalid SHA256 checksum." ;;
        esac

        [ "${#MARIADB_SHA256}" -eq 64 ] || die "Invalid SHA256 checksum length."

        log "Downloading MariaDB $MARIADB_VERSION from archive.mariadb.org"
        wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" || die "MariaDB download failed."

        log "Verifying SHA256"
        printf '%s  %s\n' "$MARIADB_SHA256" "$TMP/$ARCHIVE" | sha256sum -c - ||
                die "MariaDB checksum verification failed."

        if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/PutToDatastore.sh" ]; then
                log "Uploading verified $ARCHIVE to S3 software-cache"
                "$DS_OPS/PutToDatastore.sh" "software-cache" "$TMP/$ARCHIVE" root distributed no ||
                        log "Warning: Failed to upload $ARCHIVE to S3 software-cache"
        fi
fi

# ==================================================
# Extract archive
# ==================================================

if [ "$CLIENT_ONLY" -eq 1 ]; then
        log "Extracting MariaDB client binaries only"
        mkdir -p "$RELEASE_DIR/bin" "$RELEASE_DIR/lib"

        tar -xzf "$TMP/$ARCHIVE" -C "$TMP" || die "MariaDB client extraction failed."
        EXTRACTED_DIR="$(find "$TMP" -maxdepth 1 -mindepth 1 -type d -name 'mariadb-*' | head -n 1)"
        [ -d "$EXTRACTED_DIR" ] || die "Could not locate extracted MariaDB directory."

        mv "$EXTRACTED_DIR/bin/mariadb" \
           "$EXTRACTED_DIR/bin/mariadb-admin" \
           "$EXTRACTED_DIR/bin/mariadb-dump" \
           "$EXTRACTED_DIR/bin/mariadb-check" "$RELEASE_DIR/bin/"
        mv "$EXTRACTED_DIR/lib/"* "$RELEASE_DIR/lib/" 2>/dev/null || true

        [ -x "$RELEASE_DIR/bin/mariadb" ] || die "MariaDB client binary not found."

        if ldd "$RELEASE_DIR/bin/mariadb" 2>&1 | grep 'not found' >/dev/null; then
                ldd "$RELEASE_DIR/bin/mariadb" >&2
                die "Missing shared libraries."
        fi
else
        log "Extracting full MariaDB server and client"
        tar -xzf "$TMP/$ARCHIVE" -C "$RELEASES" || die "MariaDB extraction failed."

        [ -x "$RELEASE_DIR/bin/mariadbd" ] || die "MariaDB server binary not found."
        [ -x "$RELEASE_DIR/scripts/mariadb-install-db" ] || die "MariaDB installation script not found."

        if ldd "$RELEASE_DIR/bin/mariadbd" 2>&1 | grep 'not found' >/dev/null; then
                ldd "$RELEASE_DIR/bin/mariadbd" >&2
                die "Missing shared libraries."
        fi
fi

chown -R root:root "$RELEASE_DIR"
chmod -R go-w "$RELEASE_DIR"
ln -s "$RELEASE_DIR" "$CURRENT"

# ==================================================
# Install executable symlinks safely
# ==================================================

log "Installing MariaDB executable symlinks"

create_link() {
    SOURCE="$1"
    DEST="$2"

    [ -e "$SOURCE" ] || die "Symlink source does not exist: $SOURCE"
    if [ -e "$DEST" ] || [ -L "$DEST" ]; then
        rm -f "$DEST" || die "Cannot remove existing file: $DEST"
    fi
    ln -s "$SOURCE" "$DEST" || die "Cannot create symlink: $DEST"
    [ -L "$DEST" ] || die "Symlink verification failed: $DEST"
}

create_link "$CURRENT/bin/mariadb" /usr/bin/mariadb
create_link /usr/bin/mariadb /usr/bin/mysql
create_link "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
create_link /usr/bin/mariadb-admin /usr/bin/mysqladmin
create_link "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
create_link /usr/bin/mariadb-dump /usr/bin/mysqldump
create_link "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

if [ "$CLIENT_ONLY" -eq 0 ]; then
        create_link "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
        create_link "$CURRENT/bin/mariadbd" /usr/sbin/mysqld
fi

# ==================================================
# Client-only branch finishes here
# ==================================================

if [ "$CLIENT_ONLY" -eq 1 ]; then
        mkdir -p "$CONFIGDIR"
        chmod 755 "$BASE" "$RELEASES" "$RELEASE_DIR" "$CURRENT/bin" "$CURRENT/lib" "$CONFIGDIR"
        chmod 755 "$CURRENT/bin/mariadb" "$CURRENT/bin/mariadb-admin" "$CURRENT/bin/mariadb-dump" "$CURRENT/bin/mariadb-check"

        cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
socket=/run/mysqld/mysqld.sock
port=$MARIADB_PORT
EOF
        chmod 644 "$CONFIGDIR/my.cnf"
        ln -sf "$CONFIGDIR/my.cnf" /etc/my.cnf

        echo ""
        echo "=========================================="
        echo " MariaDB client installation successful"
        echo "=========================================="
        mariadb --version
        echo "Version:      $MARIADB_VERSION (client-only)"
        echo "Default Port: $MARIADB_PORT"
        echo "Client:       /usr/bin/mariadb"
        echo "Config:       /etc/mysql/my.cnf"
        echo "SHA256:       $MARIADB_SHA256"
        echo ""
        exit 0
fi

# ==================================================
# Full Server Setup (Directories, Config, Init, Systemd)
# ==================================================

log "Creating filesystem layout"

mkdir -p "$DATADIR" "$LOGDIR" "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"
chown mysql:mysql "$DATADIR" "$LOGDIR"
chmod 750 "$DATADIR" "$LOGDIR"

log "Creating MariaDB configuration"

cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
socket=/run/mysqld/mysqld.sock
port=$MARIADB_PORT

[client-server]
socket=/run/mysqld/mysqld.sock
port=$MARIADB_PORT

[mysqld]
user=mysql
basedir=$CURRENT
datadir=$DATADIR

socket=/run/mysqld/mysqld.sock
pid-file=/run/mysqld/mysqld.pid

port=$MARIADB_PORT
bind-address=$BIND_ADDRESS

log-error=$LOGDIR/error.log

character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci

symbolic-links=0

!includedir $CONFIGDIR/conf.d/
!includedir $CONFIGDIR/mariadb.conf.d/
EOF

chmod 644 "$CONFIGDIR/my.cnf"
ln -sf "$CONFIGDIR/my.cnf" /etc/my.cnf

log "Initialising MariaDB database"

"$CURRENT/scripts/mariadb-install-db" \
        --no-defaults \
        --user=mysql \
        --basedir="$CURRENT" \
        --datadir="$DATADIR" \
        --auth-root-authentication-method=socket \
        --skip-test-db ||
        die "Database initialisation failed."

log "Creating systemd service"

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

log "Applying MariaDB filesystem permissions"

chown root:root "$BASE" "$RELEASES" "$RELEASE_DIR" "$CONFIGDIR" "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d" "$CONFIGDIR/my.cnf" "$UNIT"
chmod 755 "$BASE" "$RELEASES" "$RELEASE_DIR" "$CURRENT/bin" "$CURRENT/scripts" "$CONFIGDIR" "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"
chmod 755 "$CURRENT/bin/mariadbd" "$CURRENT/bin/mariadb" "$CURRENT/bin/mariadb-admin" "$CURRENT/bin/mariadb-dump" "$CURRENT/bin/mariadb-check"
chmod 644 "$CONFIGDIR/my.cnf" "$UNIT"

chown -R mysql:mysql "$DATADIR" "$LOGDIR"
chmod 750 "$DATADIR" "$LOGDIR"
find "$LOGDIR" -type f -exec chmod 640 {} \;

mkdir -p /run/mysqld
chown mysql:mysql /run/mysqld
chmod 755 /run/mysqld

log "Registering and starting MariaDB service"

systemctl daemon-reload
systemctl enable mariadb.service || die "Failed to enable MariaDB service."

if ! systemctl start mariadb.service; then
        journalctl -u mariadb.service -n 50 --no-pager >&2
        [ ! -f "$LOGDIR/error.log" ] || cat "$LOGDIR/error.log" >&2
        die "MariaDB failed to start."
fi

log "Waiting for MariaDB readiness"

ATTEMPTS=30
READY=0

while [ "$ATTEMPTS" -gt 0 ]; do
        if /usr/bin/mariadb-admin --no-defaults --protocol=socket --socket=/run/mysqld/mysqld.sock ping >/dev/null 2>&1; then
                READY=1
                break
        fi

        if ! systemctl is-active --quiet mariadb.service; then
                journalctl -u mariadb.service -n 50 --no-pager >&2
                [ ! -f "$LOGDIR/error.log" ] || cat "$LOGDIR/error.log" >&2
                die "MariaDB stopped during startup."
        fi

        ATTEMPTS=$((ATTEMPTS - 1))
        sleep 1
done

[ "$READY" -eq 1 ] || {
        journalctl -u mariadb.service -n 50 --no-pager >&2
        [ ! -f "$LOGDIR/error.log" ] || cat "$LOGDIR/error.log" >&2
        die "MariaDB did not become ready within 30 seconds."
}

systemctl is-active --quiet mariadb.service || die "MariaDB service is not active."

echo ""
echo "=========================================="
echo " MariaDB installation successful"
echo "=========================================="
mariadbd --version
echo ""
echo "Version:      $MARIADB_VERSION"
echo "Port:         $MARIADB_PORT"
echo "Bind address: $BIND_ADDRESS"
echo "Service:      mariadb.service"
echo "Server:       /usr/sbin/mariadbd"
echo "Client:       /usr/bin/mariadb"
echo "Config:       /etc/mysql/my.cnf"
echo "Data:         /var/lib/mysql"
echo "Socket:       /run/mysqld/mysqld.sock"
echo "Logs:         /var/log/mysql"
echo "SHA256:       $MARIADB_SHA256"
echo ""
echo "MariaDB is ready."
