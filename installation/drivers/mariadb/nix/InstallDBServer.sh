#!/bin/sh
set -eu

# ==================================================
# MariaDB Nix installer for Debian / Ubuntu
# ==================================================

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0

HOME="$(cat /home/homedir.dat 2>/dev/null || cat /home/buildhome.dat)"
NIX_WRAPPER="${HOME}/installation/nix_wrapper.sh"

DATADIR="/var/lib/mysql"
LOGDIR="/var/log/mysql"
CONFIGDIR="/etc/mysql"
CONFIG_FILE="${CONFIGDIR}/mariadb.conf.d/99-provisioning.cnf"
UNIT="/etc/systemd/system/mariadb.service"
TMP="/tmp/mariadb-nix-install-$$"

ARCH=""
BASE_ATTR=""
MACHINE_ROLE=""
MARIADB_STORE_DIR=""

usage() {
        cat <<EOF
Usage: $0 [--version VERSION] [OPTIONS]

Optional:
  --version VERSION       MariaDB version to install (e.g. 11.8.10)
  --port PORT             MariaDB port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  --client-only           Install MariaDB client binaries only (no server/daemon)
  -h, --help              Show help

Examples:
  $0 --version 11.8.10 --port 3307 --bind-address 0.0.0.0
  $0 --client-only
EOF
}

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

validate_arguments() {
        while [ "$#" -gt 0 ]; do
                case "$1" in
                        --version)
                                [ "$#" -ge 2 ] || die "Missing version argument."
                                MARIADB_VERSION="$2"
                                shift 2
                                ;;
                        --port)
                                [ "$#" -ge 2 ] || die "Missing port argument."
                                MARIADB_PORT="$2"
                                shift 2
                                ;;
                        --bind-address)
                                [ "$#" -ge 2 ] || die "Missing bind-address argument."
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
                                usage >&2
                                die "Unknown argument: $1"
                                ;;
                esac
        done

        if [ -n "$MARIADB_VERSION" ]; then
                case "$MARIADB_VERSION" in
                        *[!0-9.]*|.*|*.|*..*)
                                die "Invalid MariaDB version."
                                ;;
                esac
        fi

        case "$MARIADB_PORT" in
                ""|*[!0-9]*|0*)
                        die "Invalid port."
                        ;;
        esac

        [ "${#MARIADB_PORT}" -le 5 ] && [ "$MARIADB_PORT" -le 65535 ] ||
                die "Port must be between 1 and 65535."

        case "$BIND_ADDRESS" in
                ""|*[!0123456789abcdefABCDEF:.]*)
                        die "Invalid bind address."
                        ;;
        esac
}

check_environment() {
        [ "$(id -u)" -eq 0 ] || die "Run as root."

        ARCH="$(uname -m)"
        case "$ARCH" in
                x86_64|aarch64) ;;
                *) die "Unsupported architecture: $ARCH" ;;
        esac

        [ -x "$NIX_WRAPPER" ] || die "Nix wrapper not found or not executable: $NIX_WRAPPER"

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                BASE_ATTR="mariadb-client"
                MACHINE_ROLE="webserver"
        else
                BASE_ATTR="mariadb"
                MACHINE_ROLE="database"
        fi
}

check_dependencies() {
        REQUIRED_CMDS="readlink dirname grep awk find mkdir chown chmod ln"
        [ "$CLIENT_ONLY" -eq 0 ] && REQUIRED_CMDS="$REQUIRED_CMDS systemctl getent id groupadd useradd sleep journalctl"

        for CMD in $REQUIRED_CMDS; do
                command -v "$CMD" >/dev/null 2>&1 ||
                        die "Missing dependency: $CMD"
        done
}

check_existing_installation() {
        log "Checking for existing installations"

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                [ ! -e "$UNIT" ] && [ ! -L "$UNIT" ] ||
                        die "Existing MariaDB service found: $UNIT"

                for SERVICE_FILE in /lib/systemd/system/mariadb.service /usr/lib/systemd/system/mariadb.service; do
                        [ ! -e "$SERVICE_FILE" ] ||
                                die "Existing packaged MariaDB service: $SERVICE_FILE"
                done

                if systemctl is-active --quiet mariadb.service 2>/dev/null; then
                        die "MariaDB service is already running."
                fi

                if [ -d "$DATADIR" ]; then
                        [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
                                die "Database directory is not empty: $DATADIR"
                fi
        fi

        [ ! -e "$CONFIG_FILE" ] ||
                die "Existing provisioning configuration: $CONFIG_FILE"
}

prepare_environment() {
        mkdir -p "$TMP"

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
}

acquire_software() {
        log "Acquiring Nix MariaDB package via nix_wrapper.sh"

        if [ -n "$MARIADB_VERSION" ]; then
                MAJOR_MINOR_COMPACT="$(printf '%s' "$MARIADB_VERSION" | cut -d. -f1,2 | tr -d '.')"
                if ! "$NIX_WRAPPER" --machine-type "$MACHINE_ROLE" install "${BASE_ATTR}_${MAJOR_MINOR_COMPACT}" 2>/dev/null; then
                        log "Versioned Nix attribute ${BASE_ATTR}_${MAJOR_MINOR_COMPACT} not found; falling back to ${BASE_ATTR}"
                        "$NIX_WRAPPER" --machine-type "$MACHINE_ROLE" install "$BASE_ATTR" ||
                                die "Failed to install ${BASE_ATTR} via nix_wrapper.sh"
                fi
        else
                "$NIX_WRAPPER" --machine-type "$MACHINE_ROLE" install "$BASE_ATTR" ||
                        die "Failed to install ${BASE_ATTR} via nix_wrapper.sh"
        fi
}

install_software() {
        log "Resolving /nix/store symlinks for non-root execution"

        chmod 755 /nix /nix/store 2>/dev/null || true
        for LINK in /usr/local/bin/mariadb* /usr/local/bin/mysql*; do
                [ -L "$LINK" ] || continue
                TARGET="$(readlink -f "$LINK" 2>/dev/null || true)"
                case "$TARGET" in
                        /nix/store/*) ln -sf "$TARGET" "$LINK" ;;
                esac
        done

        [ -x /usr/local/bin/mariadb ] || die "Nix mariadb client binary not found in /usr/local/bin."

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                [ -x /usr/local/bin/mariadbd ] || die "Nix mariadbd server binary not found in /usr/local/bin."
                MARIADB_STORE_DIR="$(dirname "$(dirname "$(readlink -f /usr/local/bin/mariadbd)")")"
                [ -d "$MARIADB_STORE_DIR" ] || die "Could not resolve MariaDB /nix/store directory."
        fi
}

configure_software() {
        log "Creating MariaDB configuration"

        mkdir -p "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"

        cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
port = $MARIADB_PORT
socket = /run/mysqld/mysqld.sock

!includedir $CONFIGDIR/conf.d/
!includedir $CONFIGDIR/mariadb.conf.d/
EOF
        ln -sf "$CONFIGDIR/my.cnf" /etc/my.cnf

        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        mkdir -p "$DATADIR" "$LOGDIR"

        cat > "$CONFIG_FILE" <<EOF
[mysqld]
user = mysql
basedir = $MARIADB_STORE_DIR
datadir = $DATADIR
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
plugin-dir = $MARIADB_STORE_DIR/lib/plugin
port = $MARIADB_PORT
bind-address = $BIND_ADDRESS
log-error = $LOGDIR/error.log
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
symbolic-links = 0
EOF

        log "Initialising MariaDB database"
        /usr/local/bin/mariadb-install-db \
                --defaults-file=/etc/mysql/my.cnf \
                --basedir="$MARIADB_STORE_DIR" \
                --user=mysql \
                --datadir="$DATADIR" \
                --auth-root-authentication-method=socket \
                --skip-test-db ||
                die "Database initialisation failed."
}

apply_permissions() {
        log "Applying MariaDB filesystem permissions"

        chown -R root:root "$CONFIGDIR"
        chmod 755 "$CONFIGDIR" "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"
        chmod 644 "$CONFIGDIR/my.cnf"

        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        chmod 644 "$CONFIG_FILE"

        chown -R mysql:mysql "$DATADIR" "$LOGDIR"
        chmod 750 "$DATADIR" "$LOGDIR"
        find "$LOGDIR" -type f -exec chmod 640 {} \;

        mkdir -p /run/mysqld
        chown mysql:mysql /run/mysqld
        chmod 755 /run/mysqld
}

register_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Creating and registering systemd service"

        cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB Database Server (Nix)
After=network.target

[Service]
Type=simple
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/local/bin/mariadbd --defaults-file=/etc/mysql/my.cnf
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

        chown root:root "$UNIT"
        chmod 644 "$UNIT"

        systemctl daemon-reload
        systemctl enable mariadb.service || die "Failed to enable MariaDB service."
}

activate_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Starting MariaDB"

        if ! systemctl start mariadb.service; then
                journalctl -u mariadb.service -n 50 --no-pager >&2
                [ ! -f "$LOGDIR/error.log" ] || cat "$LOGDIR/error.log" >&2
                die "MariaDB failed to start."
        fi

        log "Waiting for MariaDB readiness"

        ATTEMPTS=30
        READY=0

        while [ "$ATTEMPTS" -gt 0 ]; do
                if /usr/local/bin/mariadb-admin --no-defaults --protocol=socket --socket=/run/mysqld/mysqld.sock ping >/dev/null 2>&1; then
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
}

verify_installation() {
        log "Verifying installation"

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                echo ""
                echo "=========================================="
                echo " MariaDB Nix client installation successful"
                echo "=========================================="
                /usr/local/bin/mariadb --version
                echo "Default Port: $MARIADB_PORT"
                echo "Client:       /usr/local/bin/mariadb"
                echo "Config:       /etc/mysql/my.cnf"
                echo ""
                return 0
        fi

        systemctl is-active --quiet mariadb.service || die "MariaDB service is not active."

        echo ""
        echo "=========================================="
        echo " MariaDB Nix installation successful"
        echo "=========================================="
        /usr/local/bin/mariadbd --version
        echo ""
        echo "Port:         $MARIADB_PORT"
        echo "Bind address: $BIND_ADDRESS"
        echo "Service:      mariadb.service"
        echo "Server:       /usr/local/bin/mariadbd"
        echo "Client:       /usr/local/bin/mariadb"
        echo "Store Path:   $MARIADB_STORE_DIR"
        echo "Config:       /etc/mysql/my.cnf"
        echo "Data:         $DATADIR"
        echo "Socket:       /run/mysqld/mysqld.sock"
        echo "Logs:         $LOGDIR"
        echo ""
        echo "MariaDB is ready."
}

# ==================================================
# Main Execution
# ==================================================

trap cleanup 0
trap 'exit 1' HUP INT TERM

validate_arguments "$@"
check_environment
check_dependencies
check_existing_installation
prepare_environment
acquire_software
install_software
configure_software
apply_permissions
register_services
activate_services
verify_installation
