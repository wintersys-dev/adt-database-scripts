#!/bin/sh
set -eu

# ==================================================
# PostgreSQL Pluggable Installer (nala)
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

DRIVER="nala"
PG_VERSION=""
PG_PORT="5432"
BIND_ADDRESS="127.0.0.1"

HOME="$(cat /home/homedir.dat 2>/dev/null || cat /home/buildhome.dat 2>/dev/null || echo /root)"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DRIVER_DIR="${SCRIPT_DIR}/postgres_drivers"

TMP="${HOME}/runtime/tmp/postgres-install-$$"

ARCH=""
PSQL_BIN=""
PG_ISREADY_BIN=""
RESOLVED_PG_MAJOR=""

usage() {
        cat <<EOF
Usage: $0 [--driver nala] [--version VERSION] [OPTIONS]

Optional:
  --driver DRIVER         Installation backend: nala (default: nala)
  --version VERSION       PostgreSQL major version (e.g. 17; defaults to latest supported)
  --port PORT             PostgreSQL port (default: 5432)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  -h, --help              Show help
EOF
}

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo ""; echo "==> $*"; }
cleanup() { rm -rf "$TMP"; }

validate_arguments() {
        while [ "$#" -gt 0 ]; do
                case "$1" in
                        --driver)       [ "$#" -ge 2 ] || die "Missing driver argument."; DRIVER="$2"; shift 2 ;;
                        --version)      [ "$#" -ge 2 ] || die "Missing version argument."; PG_VERSION="$2"; shift 2 ;;
                        --port)         [ "$#" -ge 2 ] || die "Missing port argument."; PG_PORT="$2"; shift 2 ;;
                        --bind-address) [ "$#" -ge 2 ] || die "Missing bind-address argument."; BIND_ADDRESS="$2"; shift 2 ;;
                        --client-only)  CLIENT_ONLY=1; shift ;;
                        --bypass-cache) BYPASS_CACHE=1; shift ;;
                        -h|--help)      usage; exit 0 ;;
                        *)              usage >&2; die "Unknown argument: $1" ;;
                esac
        done

        case "$DRIVER" in
                nala) ;;
                *) die "Unsupported driver: $DRIVER (expected: nala)" ;;
        esac

        if [ -n "$PG_VERSION" ]; then
                case "$PG_VERSION" in
                        *[!0-9.]*|.*|*.|*..*) die "Invalid PostgreSQL version." ;;
                esac
        fi

        case "$PG_PORT" in
                ""|*[!0-9]*|0*) die "Invalid port." ;;
        esac
        [ "${#PG_PORT}" -le 5 ] && [ "$PG_PORT" -le 65535 ] || die "Port must be between 1 and 65535."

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
        REQUIRED_CMDS="awk grep sed cut find mkdir chown chmod"
        [ "$CLIENT_ONLY" -eq 0 ] && REQUIRED_CMDS="$REQUIRED_CMDS systemctl getent id journalctl"

        for CMD in $REQUIRED_CMDS; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done

        driver_check_dependencies
}

check_existing_installation() {
        log "Checking for existing PostgreSQL installations (driver: $DRIVER)"

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                if systemctl is-active --quiet postgresql.service 2>/dev/null; then
                        die "PostgreSQL service is already running."
                fi
        fi

        driver_check_existing
}

prepare_environment() {
        mkdir -p "$TMP"
}

acquire_software()  { driver_acquire_software; }
install_software()  { driver_install_software; }

configure_software() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Configuring PostgreSQL ${RESOLVED_PG_MAJOR} cluster"
        driver_configure_backend
}

apply_permissions() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Applying PostgreSQL filesystem permissions"
        PG_CONF_DIR="/etc/postgresql/${RESOLVED_PG_MAJOR}/main"
        PG_DATA_DIR="/var/lib/postgresql/${RESOLVED_PG_MAJOR}/main"

        if [ -d "$PG_CONF_DIR" ]; then
                chown -R postgres:postgres "$PG_CONF_DIR"
                chmod 750 "$PG_CONF_DIR"
        fi

        if [ -d "$PG_DATA_DIR" ]; then
                chown -R postgres:postgres "$PG_DATA_DIR"
                chmod 700 "$PG_DATA_DIR"
        fi
}

register_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        driver_register_services
        systemctl daemon-reload
        systemctl enable postgresql.service || die "Failed to enable PostgreSQL service."
}

activate_services() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0

        log "Starting PostgreSQL"
        if ! systemctl restart postgresql.service; then
                journalctl -u postgresql.service -n 50 --no-pager >&2
                die "PostgreSQL failed to start."
        fi
}

verify_installation() {
        log "Verifying PostgreSQL installation (driver: $DRIVER)"
        "$PSQL_BIN" --version

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                systemctl is-active --quiet postgresql.service || die "PostgreSQL service is not active."
                "$PG_ISREADY_BIN" -h 127.0.0.1 -p "$PG_PORT" >/dev/null 2>&1 ||
                        die "PostgreSQL is not accepting connections on port ${PG_PORT}."
                echo "PostgreSQL ${RESOLVED_PG_MAJOR} ($DRIVER) ready on ${BIND_ADDRESS}:${PG_PORT}"
        else
                echo "PostgreSQL client ($DRIVER) ready."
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
