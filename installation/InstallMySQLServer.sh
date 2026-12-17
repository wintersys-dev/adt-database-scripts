#!/bin/sh
set -eu

# ==================================================
# Oracle MySQL Community Server binary installer
# Debian / Ubuntu
# POSIX shell
# ==================================================

MYSQL_VERSION=""
MYSQL_PORT="3306"
BIND_ADDRESS="127.0.0.1"

MYSQL_GPG_KEY_ID="B7B3B788A8D3785C"
MYSQL_GPG_FINGERPRINT="BCA43417C3B485DD128EC6D4B7B3B788A8D3785C"

# ==================================================
# Argument parsing
# ==================================================

usage() {
    cat <<EOF
Usage: $0 --version VERSION [OPTIONS]

Required:
  --version VERSION       MySQL version to install

Optional:
  --port PORT             MySQL port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  -h, --help              Show help

Examples:
  $0 --version 8.4.13
  $0 --version 8.4.13 --port 3307
  $0 --version 8.4.13 --port 3307 --bind-address 0.0.0.0
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing version." >&2
                exit 1
            }
            MYSQL_VERSION="$2"
            shift 2
            ;;
        --port)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing port." >&2
                exit 1
            }
            MYSQL_PORT="$2"
            shift 2
            ;;
        --bind-address)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing bind address." >&2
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
# Validation
# ==================================================

[ -n "$MYSQL_VERSION" ] || {
    echo "ERROR: --version is required." >&2
    usage >&2
    exit 1
}

case "$MYSQL_VERSION" in
    *[!0-9.]*|.*|*.|*..*)
        echo "ERROR: Invalid MySQL version." >&2
        exit 1
        ;;
esac

case "$MYSQL_PORT" in
    ""|*[!0-9]*|0*)
        echo "ERROR: Invalid port." >&2
        exit 1
        ;;
esac

[ "${#MYSQL_PORT}" -le 5 ] ||
    { echo "ERROR: Invalid port." >&2; exit 1; }

[ "$MYSQL_PORT" -le 65535 ] ||
    { echo "ERROR: Port must be 1-65535." >&2; exit 1; }

case "$BIND_ADDRESS" in
    ""|*[!0123456789abcdefABCDEF:.]*)
        echo "ERROR: Invalid bind address." >&2
        exit 1
        ;;
esac

# ==================================================
# Root check
# ==================================================

[ "$(id -u)" -eq 0 ] ||
    { echo "ERROR: Run as root." >&2; exit 1; }

# ==================================================
# Architecture
# ==================================================

ARCH="$(uname -m)"

case "$ARCH" in
    x86_64|aarch64) ;;
    *)
        echo "ERROR: Unsupported architecture: $ARCH" >&2
        exit 1
        ;;
esac

# ==================================================
# Dependencies
# ==================================================

for CMD in \
    wget tar xz gpg sha256sum systemctl ldd \
    grep awk find getent id groupadd useradd \
    mkdir chown chmod ln sleep journalctl su
do
    command -v "$CMD" >/dev/null 2>&1 || {
        echo "ERROR: Missing dependency: $CMD" >&2
        exit 1
    }
done

# ==================================================
# Paths
# ==================================================

BASE="/opt/mysql"
RELEASES="$BASE/releases"

MYSQL_SERIES="${MYSQL_VERSION%.*}"

RELEASE_NAME="mysql-${MYSQL_VERSION}-linux-glibc2.28-${ARCH}"
RELEASE_DIR="$RELEASES/$RELEASE_NAME"

CURRENT="$BASE/current"

CONFIGDIR="/etc/mysql"
DATADIR="/var/lib/mysql"
LOGDIR="/var/log/mysql"

MYSQL_FILES="$DATADIR/mysql-files"

UNIT="/etc/systemd/system/mysql.service"

ARCHIVE="${RELEASE_NAME}.tar.xz"

DOWNLOAD_URL="https://dev.mysql.com/get/Downloads/MySQL-${MYSQL_SERIES}/${ARCHIVE}"

TMP="/tmp/mysql-install-$$"

# ==================================================
# Helpers
# ==================================================

log() {
    echo ""
    echo "==> $*"
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

cleanup() {
    rm -rf "$TMP"
}

trap cleanup 0
trap 'exit 1' HUP INT TERM

# ==================================================
# Check existing installations
# ==================================================

log "Checking existing installations"

[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] ||
    die "Existing MySQL installation: $CURRENT"

[ ! -e "$CONFIGDIR" ] ||
    die "Existing MySQL configuration: $CONFIGDIR"

[ ! -e "$UNIT" ] ||
    die "Existing MySQL systemd service."

for SERVICE_FILE in \
    /lib/systemd/system/mysql.service \
    /usr/lib/systemd/system/mysql.service
do
    [ ! -e "$SERVICE_FILE" ] ||
        die "Existing packaged MySQL service: $SERVICE_FILE"
done

if systemctl is-active --quiet mariadb.service; then
    die "MariaDB is running. Stop and remove it first."
fi

if systemctl is-active --quiet mysql.service; then
    die "MySQL is already running."
fi

for PATHNAME in \
    /usr/sbin/mysqld \
    /usr/bin/mysql \
    /usr/bin/mysqladmin \
    /usr/bin/mysqldump \
    /usr/bin/mysqlcheck \
    /usr/bin/mysqlshow \
    /usr/bin/mysqlimport \
    /usr/bin/mysqlbinlog
do
    [ ! -e "$PATHNAME" ] && [ ! -L "$PATHNAME" ] ||
        die "Existing executable: $PATHNAME"
done

if [ -d "$DATADIR" ]; then
    [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
        die "Database directory is not empty."
fi

# ==================================================
# Temporary directory
# ==================================================

umask 077

mkdir -p "$TMP" "$TMP/gnupg"
chmod 700 "$TMP/gnupg"

# ==================================================
# Create mysql account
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

[ "$(id -gn mysql)" = "mysql" ] ||
    die "mysql user has an unexpected primary group."

# ==================================================
# Download MySQL GPG signing key
# ==================================================

log "Retrieving Oracle MySQL signing key"

gpg --batch \
    --homedir "$TMP/gnupg" \
    --keyserver hkps://keyserver.ubuntu.com \
    --recv-keys "$MYSQL_GPG_KEY_ID" ||
    die "Failed to retrieve MySQL signing key."

ACTUAL_FINGERPRINT=$(
    gpg --batch \
        --homedir "$TMP/gnupg" \
        --with-colons \
        --fingerprint "$MYSQL_GPG_KEY_ID" |
    awk -F: '$1 == "fpr" { print $10; exit }'
)

[ "$ACTUAL_FINGERPRINT" = "$MYSQL_GPG_FINGERPRINT" ] ||
    die "MySQL signing key fingerprint mismatch."

log "Oracle signing key fingerprint verified"

# ==================================================
# Download MySQL binary
# ==================================================

log "Downloading MySQL $MYSQL_VERSION"

wget -q -O "$TMP/$ARCHIVE" "$DOWNLOAD_URL" ||
    die "MySQL download failed."

[ -s "$TMP/$ARCHIVE" ] ||
    die "Downloaded archive is empty."

# ==================================================
# Download detached signature
# ==================================================

log "Downloading MySQL signature"

wget -q -O "$TMP/$ARCHIVE.asc" \
    "$DOWNLOAD_URL.asc" ||
    die "Failed to download MySQL signature."

# ==================================================
# Verify signature
# ==================================================

log "Verifying Oracle GPG signature"

gpg --batch \
    --homedir "$TMP/gnupg" \
    --verify "$TMP/$ARCHIVE.asc" "$TMP/$ARCHIVE" ||
    die "MySQL GPG signature verification failed."

log "MySQL signature successfully verified"

# Calculate SHA256 for artifact caching

MYSQL_SHA256=$(
    sha256sum "$TMP/$ARCHIVE" | awk '{print $1}'
)

log "MySQL SHA256: $MYSQL_SHA256"

# ==================================================
# Extract binary archive
# ==================================================

log "Extracting MySQL"

mkdir -p "$RELEASES"

tar -xJf "$TMP/$ARCHIVE" -C "$RELEASES" ||
    die "MySQL extraction failed."

[ -x "$RELEASE_DIR/bin/mysqld" ] ||
    die "MySQL server binary not found."

[ -x "$RELEASE_DIR/bin/mysql" ] ||
    die "MySQL client binary not found."

# ==================================================
# Check shared libraries
# ==================================================

log "Checking shared libraries"

if ldd "$RELEASE_DIR/bin/mysqld" 2>&1 |
    grep 'not found' >/dev/null
then
    ldd "$RELEASE_DIR/bin/mysqld" >&2
    die "Missing MySQL shared libraries."
fi

# ==================================================
# Protect installation files
# ==================================================

chown -R root:root "$RELEASE_DIR"

chmod 755 "$BASE"
chmod 755 "$RELEASES"
chmod 755 "$RELEASE_DIR"
chmod 755 "$RELEASE_DIR/bin"

# ==================================================
# Create current symlink
# ==================================================

ln -s "$RELEASE_DIR" "$CURRENT"

# ==================================================
# Create directories
# ==================================================

log "Creating filesystem layout"

mkdir -p \
    "$DATADIR" \
    "$LOGDIR" \
    "$MYSQL_FILES" \
    "$CONFIGDIR/conf.d"

chown -R mysql:mysql "$DATADIR"
chown mysql:mysql "$LOGDIR"

chmod 750 "$DATADIR"
chmod 750 "$MYSQL_FILES"
chmod 750 "$LOGDIR"

# ==================================================
# Create MySQL configuration
# ==================================================

log "Creating MySQL configuration"

cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
socket=/run/mysqld/mysqld.sock
port=$MYSQL_PORT
default-character-set=utf8mb4

[mysqld]
user=mysql

basedir=$CURRENT
datadir=$DATADIR

socket=/run/mysqld/mysqld.sock
pid-file=/run/mysqld/mysqld.pid

port=$MYSQL_PORT
bind-address=$BIND_ADDRESS

log-error=$LOGDIR/error.log

secure-file-priv=$MYSQL_FILES

character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci

mysqlx=0

symbolic-links=0

!includedir $CONFIGDIR/conf.d/
EOF

chown root:root "$CONFIGDIR"
chown root:root "$CONFIGDIR/conf.d"
chown root:root "$CONFIGDIR/my.cnf"

chmod 755 "$CONFIGDIR"
chmod 755 "$CONFIGDIR/conf.d"
chmod 644 "$CONFIGDIR/my.cnf"

touch "$LOGDIR/error.log"
chown mysql:mysql "$LOGDIR/error.log"
chmod 640 "$LOGDIR/error.log"

# ==================================================
# Validate configuration as mysql
# ==================================================

log "Validating MySQL configuration"

su -s /bin/sh mysql -c \
    "$CURRENT/bin/mysqld --defaults-file=$CONFIGDIR/my.cnf --verbose --help >/dev/null" ||
    die "MySQL configuration validation failed."

# ==================================================
# Initialise database
# ==================================================

log "Initialising MySQL database"

"$CURRENT/bin/mysqld" \
    --defaults-file="$CONFIGDIR/my.cnf" \
    --initialize \
    --user=mysql ||
    die "MySQL database initialisation failed."

# ==================================================
# Install executable symlinks
# ==================================================

log "Installing executable symlinks"

ln -s "$CURRENT/bin/mysqld" /usr/sbin/mysqld

for TOOL in \
    mysql \
    mysqladmin \
    mysqldump \
    mysqlcheck \
    mysqlshow \
    mysqlimport \
    mysqlbinlog
do
    if [ -x "$CURRENT/bin/$TOOL" ]; then
        ln -s "$CURRENT/bin/$TOOL" "/usr/bin/$TOOL"
    fi
done

# ==================================================
# Create systemd service
# ==================================================

log "Creating systemd service"

cat > "$UNIT" <<'EOF'
[Unit]
Description=Oracle MySQL database server
After=network.target

[Service]
Type=simple

User=mysql
Group=mysql

RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755

ExecStart=/usr/sbin/mysqld --defaults-file=/etc/mysql/my.cnf

Restart=on-failure
RestartSec=5

LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

chown root:root "$UNIT"
chmod 644 "$UNIT"

# ==================================================
# Enable and start MySQL
# ==================================================

log "Registering MySQL service"

systemctl daemon-reload

systemctl enable mysql.service ||
    die "Failed to enable MySQL service."

log "Starting MySQL"

if ! systemctl start mysql.service; then
    journalctl -u mysql.service -n 60 --no-pager >&2
    cat "$LOGDIR/error.log" >&2
    die "MySQL failed to start."
fi

# ==================================================
# Wait for readiness
# ==================================================

log "Waiting for MySQL readiness"

ATTEMPTS=30
READY=0

while [ "$ATTEMPTS" -gt 0 ]; do

    if systemctl is-active --quiet mysql.service &&
        [ -S /run/mysqld/mysqld.sock ]
    then
        if "$CURRENT/bin/mysqladmin" \
            --no-defaults \
            --protocol=socket \
            --socket=/run/mysqld/mysqld.sock \
            ping >/dev/null 2>&1
        then
            READY=1
            break
        fi
    fi

    if ! systemctl is-active --quiet mysql.service; then
        journalctl -u mysql.service -n 60 --no-pager >&2
        cat "$LOGDIR/error.log" >&2
        die "MySQL stopped during startup."
    fi

    ATTEMPTS=$((ATTEMPTS - 1))
    sleep 1
done

[ "$READY" -eq 1 ] ||
    die "MySQL did not become ready within 30 seconds."

# ==================================================
# Final verification
# ==================================================

log "Verifying installation"

systemctl is-active --quiet mysql.service ||
    die "MySQL service is not active."

echo ""
echo "=========================================="
echo " Oracle MySQL installation successful"
echo "=========================================="
echo ""

"$CURRENT/bin/mysqld" --version

echo ""
echo "Version:      $MYSQL_VERSION"
echo "Architecture: $ARCH"
echo "Port:         $MYSQL_PORT"
echo "Bind address: $BIND_ADDRESS"
echo "Service:      mysql.service"
echo "Server:       /usr/sbin/mysqld"
echo "Client:       /usr/bin/mysql"
echo "Config:       $CONFIGDIR/my.cnf"
echo "Data:         $DATADIR"
echo "Socket:       /run/mysqld/mysqld.sock"
echo "Logs:         $LOGDIR"
echo "SHA256:       $MYSQL_SHA256"
echo ""
echo "MySQL is ready."
echo ""
echo "IMPORTANT:"
echo "MySQL generated a temporary root password."
echo "Retrieve it with:"
echo ""
echo "grep 'temporary password' $LOGDIR/error.log"
echo ""
echo "Change the password before production use."
echo ""



