#!/bin/sh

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
set -eu

# ==================================================
# MariaDB Pluggable Installer (tarball | nala)
# ==================================================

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

DRIVER="tarball"
MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0
BYPASS_CACHE=0

HOME="$(cat /home/homedir.dat 2>/dev/null || cat /home/buildhome.dat 2>/dev/null || echo /root)"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DRIVER_DIR="${SCRIPT_DIR}/drivers"

DATADIR="/var/lib/mysql"
LOGDIR="/var/log/mysql"
CONFIGDIR="/etc/mysql"
CONFIG_FILE="${CONFIGDIR}/mariadb.conf.d/99-provisioning.cnf"
UNIT="/etc/systemd/system/mariadb.service"
TMP="${HOME}/runtime/tmp/mariadb-install-$$"

ARCH=""
MARIADB_BIN=""
MARIADBD_BIN=""
MARIADB_ADMIN_BIN=""
CACHE_UPLOAD_PID=""

usage() {
        cat <<EOF
Usage: $0 [--driver tarball|nala] [--version VERSION] [OPTIONS]

Optional:
  --driver DRIVER         Installation backend: tarball, nala (default: tarball)
  --version VERSION       MariaDB version (required for tarball, optional for nala)
  --port PORT             MariaDB port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  --client-only           Install MariaDB client binaries only (no server/daemon)
  --bypass-cache          Skip reading from S3 software-cache and download fresh
  -h, --help              Show help
EOF
}

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo ""; echo "==> $*"; }

cleanup() {
        [ -n "$CACHE_UPLOAD_PID" ] && wait "$CACHE_UPLOAD_PID" 2>/dev/null || true
        rm -rf "$TMP"
}

validate_arguments() {
        while [ "$#" -gt 0 ]; do
                case "$1" in
                        --driver)       [ "$#" -ge 2 ] || die "Missing driver argument."; DRIVER="$2"; shift 2 ;;
                        --version)      [ "$#" -ge 2 ] || die "Missing version argument."; MARIADB_VERSION="$2"; shift 2 ;;
                        --port)         [ "$#" -ge 2 ] || die "Missing port argument."; MARIADB_PORT="$2"; shift 2 ;;
                        --bind-address) [ "$#" -ge 2 ] || die "Missing bind-address argument."; BIND_ADDRESS="$2"; shift 2 ;;
                        --client-only)  CLIENT_ONLY=1; shift ;;
                        --bypass-cache) BYPASS_CACHE=1; shift ;;
                        -h|--help)      usage; exit 0 ;;
                        *)              usage >&2; die "Unknown argument: $1" ;;
                esac
        done

        case "$DRIVER" in
                tarball|nala) ;;
                *) die "Unsupported driver: $DRIVER (expected: tarball, nala)" ;;
        esac

        if [ -n "$MARIADB_VERSION" ]; then
                case "$MARIADB_VERSION" in
                        *[!0-9.]*|.*|*.|*..*) die "Invalid MariaDB version." ;;
                esac
        fi

        case "$MARIADB_PORT" in
                ""|*[!0-9]*|0*) die "Invalid port." ;;
        esac
        [ "${#MARIADB_PORT}" -le 5 ] && [ "$MARIADB_PORT" -le 65535 ] || die "Port must be between 1 and 65535."

        case "$BIND_ADDRESS" in
                ""|*[!0123456789abcdefABCDEF:.]*) die "Invalid bind address." ;;
        esac
}

check_environment() {
        [ "$(id -u)" -eq 0 ] || die "Run as root."

        ARCH="$(uname -m)"
        case "$ARCH" in
                x86_64|aarch64) ;;
                *) die "Unsupported architecture: $ARCH" ;;
        esac

        [ -r "${DRIVER_DIR}/${DRIVER}.sh" ] || die "Driver file not found: ${DRIVER_DIR}/${DRIVER}.sh"
        . "${DRIVER_DIR}/${DRIVER}.sh"
}

check_dependencies() {
        REQUIRED_CMDS="grep awk find mkdir chown chmod ln"
        [ "$CLIENT_ONLY" -eq 0 ] && REQUIRED_CMDS="$REQUIRED_CMDS systemctl getent id groupadd useradd journalctl"

        for CMD in $REQUIRED_CMDS; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done

        driver_check_dependencies
}

check_existing_installation() {
        log "Checking for existing installations (driver: $DRIVER)"

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                if systemctl is-active --quiet mariadb.service 2>/dev/null; then
                        die "MariaDB service is already running."
                fi
                if [ -d "$DATADIR" ]; then
                        [ -z "$(find "$DATADIR" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
                                die "Database directory is not empty: $DATADIR"
                fi
        fi

        [ ! -e "$CONFIG_FILE" ] || die "Existing provisioning configuration: $CONFIG_FILE"
        driver_check_existing
}

prepare_environment() {
        mkdir -p "$TMP"

        if [ "$CLIENT_ONLY" -eq 0 ] && [ "$DRIVER" != "nala" ]; then
                log "Checking mysql system account"
                getent group mysql >/dev/null 2>&1 || groupadd --system mysql
                id mysql >/dev/null 2>&1 || useradd --system --gid mysql --home-dir /nonexistent --shell /usr/sbin/nologin mysql
                id mysql >/dev/null 2>&1 || die "Failed to create mysql user."
        fi
}

acquire_software()  { driver_acquire_software; }
install_software()  { driver_install_software; }

configure_software() {
        log "Writing shared MariaDB configuration"
        mkdir -p "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"

        if [ "$DRIVER" != "nala" ]; then
                cat > "$CONFIGDIR/my.cnf" <<EOF
[client]
port = $MARIADB_PORT
socket = /run/mysqld/mysqld.sock

!includedir $CONFIGDIR/conf.d/
!includedir $CONFIGDIR/mariadb.conf.d/
EOF
                ln -sfn "$CONFIGDIR/my.cnf" /etc/my.cnf
        fi

        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        mkdir -p "$DATADIR" "$LOGDIR"
        cat > "$CONFIG_FILE" <<EOF
[mysqld]
port = $MARIADB_PORT
bind-address = $BIND_ADDRESS
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
EOF

        driver_configure_backend
}

apply_permissions() {
        log "Applying MariaDB filesystem permissions"
        chown -R root:root "$CONFIGDIR"
        chmod 755 "$CONFIGDIR" "$CONFIGDIR/conf.d" "$CONFIGDIR/mariadb.conf.d"
        [ -f "$CONFIGDIR/my.cnf" ] && chmod 644 "$CONFIGDIR/my.cnf"

        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        chmod 644 "$CONFIG_FILE"
        chown -R mysql:mysql "$DATADIR" "$LOGDIR"
        chmod 750 "$DATADIR" "$LOGDIR"
        find "$LOGDIR" -type f -exec chmod 640 {} +

        mkdir -p /run/mysqld
        chown mysql:mysql /run/mysqld
        chmod 755 /run/mysqld
}

register_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0
        driver_register_services
        systemctl daemon-reload
        systemctl enable mariadb.service || die "Failed to enable MariaDB service."
}

activate_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Starting MariaDB (waiting for sd_notify readiness)"
        if ! systemctl restart mariadb.service; then
                journalctl -u mariadb.service -n 50 --no-pager >&2
                [ ! -f "$LOGDIR/error.log" ] || cat "$LOGDIR/error.log" >&2
                die "MariaDB failed to start."
        fi
}

verify_installation() {
        log "Verifying installation (driver: $DRIVER)"
        "$MARIADB_BIN" --version

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                systemctl is-active --quiet mariadb.service || die "MariaDB service is not active."
                "$MARIADB_ADMIN_BIN" --no-defaults --protocol=socket --socket=/run/mysqld/mysqld.sock ping >/dev/null 2>&1 ||
                        die "MariaDB socket unresponsive."
                echo "MariaDB ($DRIVER) ready on ${BIND_ADDRESS}:${MARIADB_PORT}"
        else
                echo "MariaDB client ($DRIVER) ready."
        fi
}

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
