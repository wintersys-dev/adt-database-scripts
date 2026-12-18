#!/bin/sh
set -x
set -eu

# ==================================================
# MariaDB binary installer for Debian / Ubuntu
# ==================================================

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"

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
  -h, --help              Show help

Examples:
  $0 --version 11.8.10
  $0 --version 11.8.10 --port 3307
  $0 --version 11.8.10 --port 3307 --bind-address 0.0.0.0
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing version argument." >&2
                exit 1
            }
            MARIADB_VERSION="$2"
            shift 2
            ;;
        --port)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing port argument." >&2
                exit 1
            }
            MARIADB_PORT="$2"
            shift 2
            ;;
        --bind-address)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing bind-address argument." >&2
                exit 1
            }
            BIND_ADDRESS="$2"
            shift 2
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

[ -n "$MARIADB_VERSION" ] || {
        echo "ERROR: --version is required." >&2
        usage >&2
        exit 1
}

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

[ "${#MARIADB_PORT}" -le 5 ] || {
        echo "ERROR: Port must be between 1 and 65535." >&2
        exit 1
}

[ "$MARIADB_PORT" -le 65535 ] || {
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

[ "$(id -u)" -eq 0 ] || {
        echo "ERROR: Run as root." >&2
        exit 1
}

ARCH="$(uname -m)"

case "$ARCH" in
        x86_64|aarch64) ;;
        *)
                echo "ERROR: Unsupported architecture: $ARCH" >&2
                exit 1
                ;;
esac

for CMD in \
        wget tar sha256sum systemctl ldd grep awk find \
        getent id groupadd useradd mkdir chown chmod ln \
        sleep journalctl
do
        command -v "$CMD" >/dev/null 2>&1 || {
                echo "ERROR: Missing dependency: $CMD" >&2
                        exit 1
                }
done

# ==================================================
# Paths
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
# Check existing installations
# ==================================================

log "Checking for existing installations"

[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] ||
        die "Existing installation found: $CURRENT"

[ ! -e "$UNIT" ] && [ ! -L "$UNIT" ] ||
        die "Existing MariaDB service found."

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
# Temporary directory
# ==================================================

umask 077

mkdir -p "$TMP" "$RELEASES"

# ==================================================
# Create mysql system account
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

[ "$(id -gn mysql)" = "mysql" ] ||
        die "mysql primary group is incorrect."

log "Verified mysql account"

id mysql

# ==================================================
# Download SHA256 manifest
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
) || die "Could not find unique SHA256 checksum."

case "$MARIADB_SHA256" in
        *[!0123456789abcdefABCDEF]*)
                die "Invalid SHA256 checksum."
                ;;
esac

[ "${#MARIADB_SHA256}" -eq 64 ] ||
        die "Invalid SHA256 checksum length."

# ==================================================
# Download and verify archive without cache
# ==================================================

#log "Downloading MariaDB $MARIADB_VERSION"
#
#wget -q -O "$TMP/$ARCHIVE" \
#        "$URL/$ARCHIVE" ||
#        die "MariaDB download failed."

#log "Verifying SHA256"

#printf '%s  %s\n' \
 #       "$MARIADB_SHA256" \
  #      "$TMP/$ARCHIVE" |
   #     sha256sum -c - ||
    #    die "MariaDB checksum verification failed."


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
        ) || die "Could not find unique SHA256 checksum."

        case "$MARIADB_SHA256" in
                *[!0123456789abcdefABCDEF]*)
                        die "Invalid SHA256 checksum."
                        ;;
        esac

        [ "${#MARIADB_SHA256}" -eq 64 ] ||
                die "Invalid SHA256 checksum length."

        log "Downloading MariaDB $MARIADB_VERSION from archive.mariadb.org"

        wget -q -O "$TMP/$ARCHIVE" \
                "$URL/$ARCHIVE" ||
                die "MariaDB download failed."

        log "Verifying SHA256"

        printf '%s  %s\n' \
                "$MARIADB_SHA256" \
                "$TMP/$ARCHIVE" |
                sha256sum -c - ||
                die "MariaDB checksum verification failed."

        if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/PutToDatastore.sh" ]; then
                log "Uploading verified $ARCHIVE to S3 software-cache"
                "$DS_OPS/PutToDatastore.sh" "software-cache" "$TMP/$ARCHIVE" root distributed yes ||
                        log "Warning: Failed to upload $ARCHIVE to S3 software-cache"
        fi
fi


# ==================================================
# Extract archive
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
        die "Missing shared libraries."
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

# systemd creates /run/mysqld using RuntimeDirectory.

# ==================================================
# Create MariaDB configuration
# ==================================================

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
# Install executable symlinks safely
# ==================================================

log "Installing MariaDB executable symlinks"

create_link() {
    SOURCE="$1"
    DEST="$2"

    if [ ! -e "$SOURCE" ]; then
        die "Symlink source does not exist: $SOURCE"
    fi

    if [ -e "$DEST" ] || [ -L "$DEST" ]; then
        rm -f "$DEST" ||
            die "Cannot remove existing file: $DEST"
    fi

    ln -s "$SOURCE" "$DEST" ||
        die "Cannot create symlink: $DEST"

    [ -L "$DEST" ] ||
        die "Symlink verification failed: $DEST"
}

create_link "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
create_link "$CURRENT/bin/mariadbd" /usr/sbin/mysqld

create_link "$CURRENT/bin/mariadb" /usr/bin/mariadb
create_link /usr/bin/mariadb /usr/bin/mysql

create_link "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
create_link /usr/bin/mariadb-admin /usr/bin/mysqladmin

create_link "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
create_link /usr/bin/mariadb-dump /usr/bin/mysqldump

create_link "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

log "MariaDB executable symlinks installed successfully"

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
# Apply MariaDB filesystem permissions
# ==================================================

log "Applying MariaDB filesystem permissions"

# Installation directories
chown root:root "$BASE"
chown root:root "$RELEASES"
chown root:root "$RELEASE_DIR"

chmod 755 "$BASE"
chmod 755 "$RELEASES"
chmod 755 "$RELEASE_DIR"

# Binary directories
chmod 755 "$CURRENT/bin"
chmod 755 "$CURRENT/scripts"

# Server executable
chmod 755 "$CURRENT/bin/mariadbd"

# Configuration directories
chown root:root "$CONFIGDIR"
chown root:root "$CONFIGDIR/conf.d"
chown root:root "$CONFIGDIR/mariadb.conf.d"

chmod 755 "$CONFIGDIR"
chmod 755 "$CONFIGDIR/conf.d"
chmod 755 "$CONFIGDIR/mariadb.conf.d"

# Configuration files
chown root:root "$CONFIGDIR/my.cnf"
chmod 644 "$CONFIGDIR/my.cnf"

# Database directory
chown -R mysql:mysql "$DATADIR"
chmod 750 "$DATADIR"

# Log directory
chown -R mysql:mysql "$LOGDIR"
chmod 750 "$LOGDIR"

# Existing log files
find "$LOGDIR" -type f -exec chmod 640 {} \;

# Runtime directory
mkdir -p /run/mysqld
chown mysql:mysql /run/mysqld
chmod 755 /run/mysqld

# Systemd service
chown root:root "$UNIT"
chmod 644 "$UNIT"

# Executable symlinks
chmod 755 "$CURRENT/bin/mariadb"
chmod 755 "$CURRENT/bin/mariadb-admin"
chmod 755 "$CURRENT/bin/mariadb-dump"
chmod 755 "$CURRENT/bin/mariadb-check"

log "Filesystem permissions applied"


# ==================================================
# Enable and start MariaDB
# ==================================================

log "Registering MariaDB service"

systemctl daemon-reload

systemctl enable mariadb.service ||
        die "Failed to enable MariaDB service."

log "Starting MariaDB"

if ! systemctl start mariadb.service; then
        journalctl -u mariadb.service -n 50 --no-pager >&2
        [ ! -f "$LOGDIR/error.log" ] ||
                cat "$LOGDIR/error.log" >&2
        die "MariaDB failed to start."
fi

# ==================================================
# Wait for readiness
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

