#!/bin/sh
#: Name:        InstallMariaDB.sh
#: Purpose:     Modular MariaDB pluggable installer orchestrator for The Wintersys
#:              Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       InstallMariaDB.sh [--driver tarball|nala|source] [--version VERSION] [OPTIONS]
###################################################################################
# License Agreement:
# This file is part of The Wintersys Agile Deployment Toolkit.
# The Agile Deployment Toolkit is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
# The Agile Deployment Toolkit is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# You should have received a copy of the GNU General Public License
# along with The Agile Deployment Toolkit.  If not, see <http://gnu.org>.
###################################################################################
set -eu
umask 022

if [ -r /home/homedir.dat ]
then
        HOME="$("${CAT:-cat}" /home/homedir.dat)"
        if [ -r "${HOME}/utilities/config/Environment.sh" ]
        then
                . "${HOME}/utilities/config/Environment.sh"
        fi
elif [ -r /home/buildhome.dat ]
then
        HOME="$("${CAT:-cat}" /home/buildhome.dat)"
        if [ -r "${HOME}/utilities/config/Environment.sh" ]
        then
                . "${HOME}/utilities/config/Environment.sh"
        fi
else
        HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
        "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
        exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
GROUPADD="${GROUPADD:-$(command -v groupadd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/groupadd')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
JOURNALCTL="${JOURNALCTL:-$(command -v journalctl 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/journalctl')}"

DRIVER="nala"
MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0

DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mariadb/drivers}"

DATADIR="/var/lib/mysql"
LOGDIR="/var/log/mysql"
CONFIGDIR="/etc/mysql"
CONFIG_FILE="${CONFIGDIR}/mariadb.conf.d/99-provisioning.cnf"
UNIT="/etc/systemd/system/mariadb.service"
TMP="/var/tmp/mariadb-install-$$"

ARCH=""
MARIADB_BIN="${MARIADB:-/usr/bin/mariadb}"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

usage() {
        "${CAT:-cat}" <<EOF
Usage: $0 [--driver tarball|nala|source] [--version VERSION] [OPTIONS]

Optional:
  --driver DRIVER         Installation backend: tarball, nala, source (default: nala)
  --version VERSION       MariaDB version (required for tarball/source, optional for nala)
  --port PORT             MariaDB port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  --client-only           Install MariaDB client binaries only (no server/daemon)
  -h, --help              Show help
EOF
}

die() {
        "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2
        exit 1
}

log() {
        "${PRINTF:-printf}" "\n==> %s\n" "$*"
}

cleanup() {
        if [ -n "${TMP:-}" ] && [ -d "${TMP}" ]
        then
                "${RM:-rm}" -rf "${TMP}"
        fi
}

validate_arguments() {
        while [ "$#" -gt 0 ]
        do
                case "$1" in
                        --driver)
                                [ "$#" -ge 2 ] || die "Missing driver argument."
                                DRIVER="$2"
                                shift 2
                                ;;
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

        case "${DRIVER}" in
                tarball|nala|source)
                        ;;
                *)
                        die "Unsupported driver: ${DRIVER} (expected: tarball, nala, source)"
                        ;;
        esac

        if [ -n "${MARIADB_VERSION}" ]
        then
                case "${MARIADB_VERSION}" in
                        *[!0-9.]*|.*|*.|*..*)
                                die "Invalid MariaDB version: ${MARIADB_VERSION}"
                                ;;
                esac
        fi

        case "${MARIADB_PORT}" in
                ""|*[!0-9]*|0*)
                        die "Invalid port: ${MARIADB_PORT}"
                        ;;
        esac
        if [ "${#MARIADB_PORT}" -gt 5 ] || [ "${MARIADB_PORT}" -gt 65535 ]
        then
                die "Port must be between 1 and 65535."
        fi

        case "${BIND_ADDRESS}" in
                ""|*[!0123456789abcdefABCDEF:.]*)
                        die "Invalid bind address: ${BIND_ADDRESS}"
                        ;;
        esac
}


        check_environment() {
                [ "$("${ID:-id}" -u)" -eq 0 ] || die "Run as root."

                ARCH="$("${UNAME}" -m)"
                case "${ARCH}" in
                        x86_64|aarch64)
                                ;;
                        *)
                                die "Unsupported architecture: ${ARCH}"
                                ;;
                esac

                DRIVER_FILE="${DRIVER_DIR}/${DRIVER}.sh"
                [ -r "${DRIVER_FILE}" ] || die "Driver file not found: ${DRIVER_FILE}"

                REQUIRED_PACKAGES="$(
                        "${GREP:-grep}" '^#: Requires:' "${DRIVER_FILE}" 2>/dev/null \
                                | "${SED:-sed}" -e 's/^#: Requires:[[:space:]]*//' \
                                | "${TR:-tr}" '\n' ' ' \
                                || true
                        )"

                        if [ -n "${REQUIRED_PACKAGES}" ]
                        then
                                NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
                                [ -x "${NALA_WRAPPER}" ] || die "Missing or non-executable nala_wrapper.sh: ${NALA_WRAPPER}"
                                log "Installing driver prerequisites: ${REQUIRED_PACKAGES}"
                                # Word splitting is intentional here for space-separated package list
                                "${NALA_WRAPPER}" install -y ${REQUIRED_PACKAGES} || die "Failed to install driver prerequisites"
                        fi

                        . "${DRIVER_FILE}"
                }

        check_dependencies() {
                set -- "${GREP:-grep}" "${AWK:-awk}" "${FIND:-find}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}" "${LN:-ln}"
                if [ "${CLIENT_ONLY}" -eq 0 ]
                then
                        set -- "$@" "${SYSTEMCTL:-systemctl}" "${GETENT}" "${ID:-id}" "${GROUPADD}" "${USERADD}" "${JOURNALCTL}"
                fi

                for CMD in "$@"
                do
                        command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
                done

                driver_check_dependencies
        }

check_existing_installation() {
        log "Checking for existing installations (driver: ${DRIVER})"

        if [ "${CLIENT_ONLY}" -eq 0 ]
        then
                if "${SYSTEMCTL:-systemctl}" is-active --quiet mariadb.service 2>/dev/null
                then
                        die "MariaDB service is already running."
                fi
                if [ -d "${DATADIR}" ]
                then
                        if [ -n "$("${FIND:-find}" "${DATADIR}" -mindepth 1 -maxdepth 1 -print -quit)" ]
                        then
                                die "Database directory is not empty: ${DATADIR}"
                        fi
                fi
        fi

        [ ! -e "${CONFIG_FILE}" ] || die "Existing provisioning configuration: ${CONFIG_FILE}"
        driver_check_existing
}

prepare_environment() {
        "${MKDIR:-mkdir}" -p "${TMP}"
        "${CHMOD:-chmod}" 700 "${TMP}"

        if [ "${CLIENT_ONLY}" -eq 0 ] && [ "${DRIVER}" != "nala" ]
        then
                log "Checking mysql system account"
                "${GETENT}" group mysql >/dev/null 2>&1 || "${GROUPADD}" --system mysql
                "${ID:-id}" mysql >/dev/null 2>&1 || "${USERADD}" --system --gid mysql --home-dir /nonexistent --shell /usr/sbin/nologin mysql
                "${ID:-id}" mysql >/dev/null 2>&1 || die "Failed to create mysql user."
        fi
}

acquire_software() {
        driver_acquire_software
}

install_software() {
        driver_install_software
}

#configure_software() {
#        log "Writing shared MariaDB configuration"
#        "${MKDIR:-mkdir}" -p "${CONFIGDIR}/conf.d" "${CONFIGDIR}/mariadb.conf.d"
#
 #       if [ "${DRIVER}" != "nala" ]
  #      then
  #              "${CAT:-cat}" > "${CONFIGDIR}/my.cnf" <<EOF
#[client]
#port = ${MARIADB_PORT}
#socket = /run/mysqld/mysqld.sock

#!includedir ${CONFIGDIR}/conf.d/
#!includedir ${CONFIGDIR}/mariadb.conf.d/
#EOF
#"${LN:-ln}" -sfn "${CONFIGDIR}/my.cnf" /etc/my.cnf
#        fi
#
 #       [ "${CLIENT_ONLY}" -eq 0 ] || return 0
#
 #       "${MKDIR:-mkdir}" -p "${DATADIR}" "${LOGDIR}"
  #      "${CAT:-cat}" > "${CONFIG_FILE}" <<EOF
#[mysqld]
#port = ${MARIADB_PORT}
#bind-address = ${BIND_ADDRESS}
#character-set-server = utf8mb4
#collation-server = utf8mb4_unicode_ci
#EOF
#
#driver_configure_backend
#}

configure_software() {
	log "Writing shared MariaDB configuration"
	"${MKDIR:-mkdir}" -p "${CONFIGDIR}/conf.d" "${CONFIGDIR}/mariadb.conf.d"

	if [ "${DRIVER}" != "nala" ]
	then
		"${CAT:-cat}" > "${CONFIGDIR}/my.cnf" <<EOF
[client]
port = ${MARIADB_PORT}
socket = /run/mysqld/mysqld.sock
default-character-set = utf8mb4

!includedir ${CONFIGDIR}/conf.d/
!includedir ${CONFIGDIR}/mariadb.conf.d/
EOF
		"${LN:-ln}" -sfn "${CONFIGDIR}/my.cnf" /etc/my.cnf
	fi

	[ "${CLIENT_ONLY}" -eq 0 ] || return 0

	"${MKDIR:-mkdir}" -p "${DATADIR}" "${LOGDIR}"
	"${CHOWN:-chown}" -R mysql:mysql "${DATADIR}" "${LOGDIR}"
	"${CHMOD:-chmod}" 750 "${DATADIR}" "${LOGDIR}"

	MEM_MB="$("${AWK:-awk}" '/^MemTotal:/ {printf "%d", $2 / 1024; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '1024')"
	if [ "${MEM_MB}" -le 1536 ]
	then
		INNODB_POOL="128M"
		MAX_CONNS="30"
	else
		POOL_MB=$(( MEM_MB / 4 ))
		INNODB_POOL="${POOL_MB}M"
		MAX_CONNS=$(( MEM_MB / 32 ))
		[ "${MAX_CONNS}" -le 150 ] || MAX_CONNS=150
	fi

	BASEDIR_LINE=""
	if [ "${DRIVER}" != "nala" ]
	then
		BASEDIR_LINE="basedir = /opt/mariadb/current"
	fi

	"${CAT:-cat}" > "${CONFIG_FILE}" <<EOF
[mysqld]
port = ${MARIADB_PORT}
bind-address = ${BIND_ADDRESS}
socket = /run/mysqld/mysqld.sock
${BASEDIR_LINE}
datadir = ${DATADIR}
pid-file = /run/mysqld/mysqld.pid
log-error = ${LOGDIR}/error.log

# --- Character Set & Security ---
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
local-infile = 0
skip-name-resolve = 1

# --- Core InnoDB Memory (Auto-scaled to ${MEM_MB}MB RAM) ---
innodb_buffer_pool_size = ${INNODB_POOL}
innodb_log_buffer_size = 8M
innodb_flush_method = O_DIRECT

# --- Connection & Cache Limits ---
max_connections = ${MAX_CONNS}
thread_cache_size = 4
table_open_cache = 200
table_definition_cache = 200

# --- Per-Thread Buffers (Prevents RAM spikes) ---
sort_buffer_size = 256K
read_buffer_size = 256K
read_rnd_buffer_size = 256K
join_buffer_size = 256K
tmp_table_size = 16M
max_heap_table_size = 16M

# --- Disable Heavy Diagnostics (Saves ~100MB+ RAM) ---
performance_schema = OFF

# --- Disk & Binary Log Safety (Prevents disk fill-up) ---
binlog_expire_logs_seconds = 259200
max_binlog_size = 50M
EOF

	driver_configure_backend
}







apply_permissions() {
        log "Applying MariaDB filesystem permissions"
        "${CHOWN:-chown}" -R root:root "${CONFIGDIR}"
        "${CHMOD:-chmod}" 755 "${CONFIGDIR}" "${CONFIGDIR}/conf.d" "${CONFIGDIR}/mariadb.conf.d"
        if [ -f "${CONFIGDIR}/my.cnf" ]
        then
                "${CHMOD:-chmod}" 644 "${CONFIGDIR}/my.cnf"
        fi

        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        "${CHMOD:-chmod}" 644 "${CONFIG_FILE}"
        "${CHOWN:-chown}" -R mysql:mysql "${DATADIR}" "${LOGDIR}"
        "${CHMOD:-chmod}" 750 "${DATADIR}" "${LOGDIR}"
        "${FIND:-find}" "${LOGDIR}" -type f -exec "${CHMOD:-chmod}" 640 {} +

        "${MKDIR:-mkdir}" -p /run/mysqld
        "${CHOWN:-chown}" mysql:mysql /run/mysqld
        "${CHMOD:-chmod}" 755 /run/mysqld
}

register_services() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0
        driver_register_services
        "${SYSTEMCTL:-systemctl}" daemon-reload
        "${SYSTEMCTL:-systemctl}" enable mariadb.service || die "Failed to enable MariaDB service."
}

activate_services() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        log "Starting MariaDB (waiting for sd_notify readiness)"
        if ! "${SYSTEMCTL:-systemctl}" restart mariadb.service
        then
                "${JOURNALCTL}" -u mariadb.service -n 50 --no-pager >&2 || true
                if [ -f "${LOGDIR}/error.log" ]
                then
                        "${CAT:-cat}" "${LOGDIR}/error.log" >&2
                fi
                die "MariaDB failed to start."
        fi
}

verify_installation() {
        log "Verifying installation (driver: ${DRIVER})"
        "${MARIADB_BIN}" --version

        if [ "${CLIENT_ONLY}" -eq 0 ]
        then
                "${SYSTEMCTL:-systemctl}" is-active --quiet mariadb.service || die "MariaDB service is not active."
                "${MARIADB_ADMIN_BIN}" --no-defaults --protocol=socket --socket=/run/mysqld/mysqld.sock ping >/dev/null 2>&1 || die "MariaDB socket unresponsive."
                "${PRINTF:-printf}" "MariaDB (%s) ready on %s:%s\n" "${DRIVER}" "${BIND_ADDRESS}" "${MARIADB_PORT}"
        else
                "${PRINTF:-printf}" "MariaDB client (%s) ready.\n" "${DRIVER}"
        fi
}

trap cleanup EXIT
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




