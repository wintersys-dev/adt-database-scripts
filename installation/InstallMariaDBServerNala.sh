sh
#!/bin/sh
set -eu

# ==================================================
# MariaDB Nala installer
# Debian / Ubuntu
# POSIX shell
# ==================================================

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"

DATADIR="/var/lib/mysql"
CONFIGDIR="/etc/mysql"
CONFIG_FILE="$CONFIGDIR/mariadb.conf.d/99-provisioning.cnf"
LOGDIR="/var/log/mysql"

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

usage() {
    cat <<EOF
Usage: $0 --version VERSION [OPTIONS]

Required:
  --version VERSION
      MariaDB upstream version (e.g. 11.8.10)

Optional:
  --port PORT
      Database port (default: 3306)

  --bind-address ADDRESS
      Database bind address (default: 127.0.0.1)

  -h, --help
      Show help

Examples:

  $0 --version 11.8.10

  $0 --version 11.8.10 --port 2035

  $0 --version 11.8.10 \
     --port 2035 \
     --bind-address 0.0.0.0
EOF
}

# ==================================================
# Argument parsing
# ==================================================

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || die "Missing version"
            MARIADB_VERSION="$2"
            shift 2
            ;;
        --port)
            [ "$#" -ge 2 ] || die "Missing port"
            MARIADB_PORT="$2"
            shift 2
            ;;
        --bind-address)
            [ "$#" -ge 2 ] || die "Missing bind address"
            BIND_ADDRESS="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown argument: $1"
            ;;
    esac
done

# ==================================================
# Validation
# ==================================================

[ -n "$MARIADB_VERSION" ] ||
    die "MariaDB version is required"

case "$MARIADB_VERSION" in
    *[!0-9.]*|.*|*.|*..*)
        die "Invalid MariaDB version"
        ;;
esac

case "$MARIADB_PORT" in
    ""|*[!0-9]*|0*)
        die "Invalid port"
        ;;
esac

[ "${#MARIADB_PORT}" -le 5 ] ||
    die "Invalid port"

[ "$MARIADB_PORT" -le 65535 ] ||
    die "Port must be between 1 and 65535"

case "$BIND_ADDRESS" in
    ""|*[!0123456789abcdefABCDEF:.]*)
        die "Invalid bind address"
        ;;
esac

# ==================================================
# Root check
# ==================================================

[ "$(id -u)" -eq 0 ] ||
    die "Run as root"

# ==================================================
# Dependencies
# ==================================================

for CMD in \
    nala apt-cache dpkg-query \
    systemctl getent id \
    awk grep find mkdir \
    chown chmod sleep
do
    command -v "$CMD" >/dev/null 2>&1 ||
        die "Missing dependency: $CMD"
done

# ==================================================
# Check Nala
# ==================================================

log "Checking Nala"

nala --version >/dev/null 2>&1 ||
    die "Nala is not working"

# ==================================================
# Check existing installation
# ==================================================

log "Checking for existing installations"

if dpkg-query -W -f='${db:Status-Abbrev}' \
    mariadb-server 2>/dev/null |
    grep '^ii' >/dev/null
then
    die "MariaDB server is already installed"
fi

for PATHNAME in \
    /opt/mariadb/current \
    /usr/sbin/mariadbd \
    /usr/sbin/mysqld
do
    if [ -e "$PATHNAME" ] || [ -L "$PATHNAME" ]; then
        die "Existing MariaDB/MySQL installation: $PATHNAME"
    fi
done

if systemctl is-active --quiet mariadb.service; then
    die "MariaDB service is already running"
fi

if systemctl is-active --quiet mysql.service; then
    die "MySQL service is already running"
fi

if [ -d "$DATADIR" ]; then
    [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
        die "Database directory is not empty: $DATADIR"
fi

[ ! -e "$CONFIG_FILE" ] ||
    die "Existing provisioning configuration: $CONFIG_FILE"

# ==================================================
# Update package repositories
# ==================================================

log "Updating package repositories"

nala update ||
    die "Nala repository update failed"

# ==================================================
# Find exact MariaDB package version
# ==================================================

log "Finding MariaDB $MARIADB_VERSION"

AVAILABLE_VERSION=$(
    apt-cache madison mariadb-server |
    awk -F '|' -v wanted="$MARIADB_VERSION" '
        {
            full = $2
            gsub(/^[ \t]+|[ \t]+$/, "", full)

            upstream = full
            sub(/^[0-9]+:/, "", upstream)

            if (
                upstream == wanted ||
                index(upstream, wanted "+") == 1 ||
                index(upstream, wanted "~") == 1 ||
                index(upstream, wanted "-") == 1
            ) {
                print full
                exit
            }
        }
    '
)

[ -n "$AVAILABLE_VERSION" ] ||
    die "MariaDB version $MARIADB_VERSION not found in configured repositories"

log "Selected package version: $AVAILABLE_VERSION"

# ==================================================
# Create configuration directories
# ==================================================

log "Preparing configuration directories"

mkdir -p \
    "$CONFIGDIR/mariadb.conf.d" \
    "$DATADIR" \
    "$LOGDIR"

# ==================================================
# Install MariaDB
# ==================================================

log "Installing MariaDB $MARIADB_VERSION using Nala"

nala install -y \
    "mariadb-server=$AVAILABLE_VERSION" \
    "mariadb-client=$AVAILABLE_VERSION" ||
    die "Nala MariaDB installation failed"

# ==================================================
# Check mysql user
# ==================================================

log "Checking MariaDB system account"

id mysql >/dev/null 2>&1 ||
    die "MariaDB mysql system account was not created"

getent group mysql >/dev/null 2>&1 ||
    die "MariaDB mysql group was not created"

# ==================================================
# Configure permissions
# ==================================================

log "Applying filesystem permissions"

chown mysql:mysql "$DATADIR"
chmod 750 "$DATADIR"

chown mysql:mysql "$LOGDIR"
chmod 750 "$LOGDIR"

# ==================================================
# Configure MariaDB
# ==================================================

log "Writing MariaDB configuration"

cat > "$CONFIG_FILE" <<EOF
# Managed by install-mariadb-nala.sh

[mysqld]

port=$MARIADB_PORT
bind-address=$BIND_ADDRESS

character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci

symbolic-links=0
EOF

chown root:root "$CONFIG_FILE"
chmod 644 "$CONFIG_FILE"

# ==================================================
# Restart MariaDB
# ==================================================

log "Enabling MariaDB service"

systemctl enable mariadb.service ||
    die "Could not enable MariaDB service"

log "Restarting MariaDB"

if ! systemctl restart mariadb.service; then
    journalctl -u mariadb.service -n 60 --no-pager >&2
    die "MariaDB failed to start"
fi

# ==================================================
# Wait for readiness
# ==================================================

log "Waiting for MariaDB"

ATTEMPTS=30
READY=0

while [ "$ATTEMPTS" -gt 0 ]; do

    if systemctl is-active --quiet mariadb.service; then

        if mariadb-admin ping --silent >/dev/null 2>&1; then
            READY=1
            break
        fi

    else
        journalctl -u mariadb.service -n 60 --no-pager >&2
        die "MariaDB stopped during startup"
    fi

    ATTEMPTS=$((ATTEMPTS - 1))
    sleep 1
done

[ "$READY" -eq 1 ] ||
    die "MariaDB did not become ready"

# ==================================================
# Verify configuration
# ==================================================

log "Verifying MariaDB configuration"

ACTUAL_PORT=$(
    mariadb -NBe "SHOW VARIABLES LIKE 'port'" |
    awk '{print $2}'
)

ACTUAL_BIND=$(
    mariadb -NBe "SHOW VARIABLES LIKE 'bind_address'" |
    awk '{print $2}'
)

[ "$ACTUAL_PORT" = "$MARIADB_PORT" ] ||
    die "MariaDB port verification failed: $ACTUAL_PORT"

[ "$ACTUAL_BIND" = "$BIND_ADDRESS" ] ||
    die "MariaDB bind-address verification failed: $ACTUAL_BIND"

# ==================================================
# Final output
# ==================================================

log "MariaDB installation successful"

mariadb --version

echo ""
echo "=========================================="
echo " MariaDB Nala installation successful"
echo "=========================================="
echo ""
echo "Version:       $MARIADB_VERSION"
echo "Package:       $AVAILABLE_VERSION"
echo "Port:          $ACTUAL_PORT"
echo "Bind address:  $ACTUAL_BIND"
echo "Service:       mariadb.service"
echo "Configuration: $CONFIG_FILE"
echo "Data:          $DATADIR"
echo "Logs:          $LOGDIR"
echo "Client:        /usr/bin/mariadb"
echo ""
echo "MariaDB is ready."
echo ""
