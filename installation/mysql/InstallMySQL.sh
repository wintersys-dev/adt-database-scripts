#!/bin/sh
#: Name:        InstallMySQLServer.sh
#: Purpose:     Modular Oracle MySQL Server/Client pluggable installer orchestrator (nala + tarball + source)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     2.1
set -eu
umask 022

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]; then
	HOME="$("${CAT:-cat}" /home/buildhome.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
else
	HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
GROUPADD="${GROUPADD:-$(command -v groupadd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/groupadd')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
JOURNALCTL="${JOURNALCTL:-$(command -v journalctl 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/journalctl')}"
NPROC="${NPROC:-$(command -v nproc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/nproc')}"
RUN_SERVICE_COMMAND="${RUN_SERVICE_COMMAND:-${HOME}/utilities/processing/RunServiceCommand.sh}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DRIVER_DIR="${DRIVER_DIR:-${SCRIPT_DIR}/drivers}"
TEMPLATE_DIR="${TEMPLATE_DIR:-${SCRIPT_DIR}/templates}"
MANIFEST_DIR="${MANIFEST_DIR:-${SCRIPT_DIR}/manifests}"

DRIVER="nala"
MANIFEST_FILE="${MANIFEST_DIR}/default.manifest"
MYSQL_VERSION="auto"
MYSQL_PORT=3306
MYSQL_BIND_ADDRESS="0.0.0.0"
DATADIR="/var/lib/mysql"
MYSQL_USER="mysql"
MYSQL_GROUP="mysql"
SERVER_ID=1
ROOT_PASSWORD=""
BUILD_ONLY=0
CLIENT_ONLY=0

UNIT="/etc/systemd/system/mysql.service"
TMP="/var/tmp/mysql-install-$$"
ARCH=""
BASEDIR="/usr"
MYSQL_BIN="/usr/sbin/mysqld"
CONFIG_FILE="/etc/mysql/my.cnf"

TOTAL_MB=1024
CPU_CORES=1
INNODB_BUFFER_POOL_MB=384
INNODB_REDO_LOG_MB=192
MAX_CONNECTIONS=100
THREAD_CACHE_SIZE=16
TABLE_OPEN_CACHE=1024
TABLE_DEFINITION_CACHE=1024
OPEN_FILES_LIMIT=4096
TMP_TABLE_MB=32

usage() {
	"${CAT:-cat}" <<EOF
Usage: $0 [--driver nala|tarball|source] [OPTIONS]
  --driver DRIVER         nala, tarball, or source (default: nala)
  --manifest PATH         Manifest file (default: manifests/default.manifest)
  --version VERSION       auto (nala) or X.Y.Z (e.g. 8.4.4 / 9.2.0)
  --port PORT             TCP port (default: 3306)
  --bind-address IP       Bind address (default: 0.0.0.0)
  --datadir PATH          Data directory (default: /var/lib/mysql)
  --server-id ID          Replication server-id (default: 1)
  --root-password PASS    Optional initial root password (auth_socket enabled by default)
  --client-only           Install MySQL client utilities only (skip server daemon)
  --build-only            Compile/stage binary release only (for upgrades)
  -h, --help              Show help
EOF
}

die() { "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2; exit 1; }
log() { "${PRINTF:-printf}" "\n==> %s\n" "$*"; }
cleanup() { [ -n "${TMP:-}" ] && [ -d "${TMP}" ] && "${RM:-rm}" -rf "${TMP}"; }

load_manifest_defaults() {
	[ -r "${MANIFEST_FILE}" ] || return 0
	while IFS= read -r LINE || [ -n "${LINE}" ]; do
		case "${LINE}" in ""|\#*) continue ;; esac
		KEY="${LINE%%=*}"
		VAL="${LINE#*=}"
		case "${KEY}" in
			MYSQL_VERSION)      MYSQL_VERSION="${VAL}" ;;
			MYSQL_PORT)         MYSQL_PORT="${VAL}" ;;
			MYSQL_BIND_ADDRESS) MYSQL_BIND_ADDRESS="${VAL}" ;;
			MYSQL_DATADIR)      DATADIR="${VAL}" ;;
			MYSQL_USER)         MYSQL_USER="${VAL}" ;;
			MYSQL_GROUP)        MYSQL_GROUP="${VAL}" ;;
			MYSQL_SERVER_ID)    SERVER_ID="${VAL}" ;;
		esac
	done < "${MANIFEST_FILE}"
}

validate_arguments() {
	for ARG in "$@"; do
		case "${ARG}" in --manifest=*) MANIFEST_FILE="${ARG#--manifest=}" ;; esac
	done
	PREV=""
	for ARG in "$@"; do
		[ "${PREV}" = "--manifest" ] && MANIFEST_FILE="${ARG}"
		PREV="${ARG}"
	done

	load_manifest_defaults

	while [ "$#" -gt 0 ]; do
		case "$1" in
			--driver)        [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
			--manifest)      [ "$#" -ge 2 ] || die "Missing manifest"; MANIFEST_FILE="$2"; shift 2 ;;
			--version)       [ "$#" -ge 2 ] || die "Missing version"; MYSQL_VERSION="$2"; shift 2 ;;
			--port)          [ "$#" -ge 2 ] || die "Missing port"; MYSQL_PORT="$2"; shift 2 ;;
			--bind-address)  [ "$#" -ge 2 ] || die "Missing bind-address"; MYSQL_BIND_ADDRESS="$2"; shift 2 ;;
			--datadir)       [ "$#" -ge 2 ] || die "Missing datadir"; DATADIR="$2"; shift 2 ;;
			--server-id)     [ "$#" -ge 2 ] || die "Missing server-id"; SERVER_ID="$2"; shift 2 ;;
			--root-password) [ "$#" -ge 2 ] || die "Missing root-password"; ROOT_PASSWORD="$2"; shift 2 ;;
			--client-only)   CLIENT_ONLY=1; shift 1 ;;
			--build-only)    BUILD_ONLY=1; shift 1 ;;
			-h|--help)       usage; exit 0 ;;
			*)               usage >&2; die "Unknown argument: $1" ;;
		esac
	done

	case "${DRIVER}" in *[!a-zA-Z0-9_-]*|"") die "Invalid driver: ${DRIVER}" ;; esac
	[ "${CLIENT_ONLY}" -eq 1 ] || [ -r "${TEMPLATE_DIR}/my.cnf.tpl" ] || die "Missing template: ${TEMPLATE_DIR}/my.cnf.tpl"
	case "${MYSQL_PORT}" in ""|*[!0-9]*|0*) die "Invalid port: ${MYSQL_PORT}" ;; esac
	[ "${#MYSQL_PORT}" -gt 5 ] || [ "${MYSQL_PORT}" -gt 65535 ] && die "Port out of range"
	case "${SERVER_ID}" in ""|*[!0-9]*|0) die "Invalid server-id: ${SERVER_ID}" ;; esac
}
check_environment() {
	[ "$("${ID:-id}" -u)" -eq 0 ] || die "Run as root."
	ARCH="$("${UNAME}" -m)"
	case "${ARCH}" in x86_64|aarch64) ;; *) die "Unsupported architecture: ${ARCH}" ;; esac

	DRIVER_FILE="${DRIVER_DIR}/${DRIVER}.sh"
	[ -r "${DRIVER_FILE}" ] || die "Driver file not found: ${DRIVER_FILE}"
	. "${DRIVER_FILE}"
}

check_existing_installation() {
	log "Checking existing installations (mysql, driver: ${DRIVER}, client-only: ${CLIENT_ONLY})"
	if [ "${BUILD_ONLY}" -eq 0 ] && [ "${CLIENT_ONLY}" -eq 0 ]; then
		[ -x "${RUN_SERVICE_COMMAND}" ] || die "Missing service helper: ${RUN_SERVICE_COMMAND}"
		[ ! -x "${MYSQL_BIN}" ] || die "MySQL is already installed at ${MYSQL_BIN}."
	fi
	driver_check_existing
}

check_dependencies() {
	REQUIRED_PACKAGES="$("${GREP:-grep}" '^#: Requires:' "${DRIVER_FILE}" 2>/dev/null | "${SED:-sed}" -e 's/^#: Requires:[[:space:]]*//' | "${TR:-tr}" '\n' ' ' || true)"
	if [ -n "${REQUIRED_PACKAGES}" ]; then
		NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
		[ -x "${NALA_WRAPPER}" ] || die "Missing nala_wrapper.sh: ${NALA_WRAPPER}"
		log "Installing prerequisites: ${REQUIRED_PACKAGES}"
		"${NALA_WRAPPER}" install -y ${REQUIRED_PACKAGES} || die "Prerequisite install failed"
	fi

	for CMD in "${GREP:-grep}" "${AWK:-awk}" "${SED:-sed}" "${SYSTEMCTL:-systemctl}" "${GETENT}" "${ID:-id}" "${GROUPADD}" "${USERADD}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}" "${LN:-ln}" "${RM:-rm}" "${WGET:-wget}" "${JOURNALCTL}" "${NPROC}"
	do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done

	driver_check_dependencies
}

prepare_environment() {
	"${MKDIR:-mkdir}" -p "${TMP}" && "${CHMOD:-chmod}" 700 "${TMP}"
	if [ "${CLIENT_ONLY}" -eq 0 ]; then
		"${GETENT}" group "${MYSQL_GROUP}" >/dev/null 2>&1 || "${GROUPADD}" --system "${MYSQL_GROUP}"
		"${ID:-id}" "${MYSQL_USER}" >/dev/null 2>&1 || "${USERADD}" --system --gid "${MYSQL_GROUP}" --home-dir "${DATADIR}" --shell /usr/sbin/nologin "${MYSQL_USER}"
		"${MKDIR:-mkdir}" -p "${DATADIR}" /etc/mysql /etc/mysql/mysql.conf.d /var/log/mysql /run/mysqld
		"${CHOWN:-chown}" -R "${MYSQL_USER}:${MYSQL_GROUP}" "${DATADIR}" /var/log/mysql /run/mysqld
		"${CHMOD:-chmod}" 750 "${DATADIR}" /var/log/mysql
	fi
}

resolve_auto_sizing() {
	TOTAL_MB="$("${AWK:-awk}" '/^MemTotal:/ {printf "%d", $2 / 1024}' /proc/meminfo 2>/dev/null || true)"
	[ -n "${TOTAL_MB}" ] && [ "${TOTAL_MB}" -gt 0 ] || TOTAL_MB=1024

	CPU_CORES="$("${NPROC}" 2>/dev/null || "${PRINTF:-printf}" '1')"
	[ -n "${CPU_CORES}" ] && [ "${CPU_CORES}" -gt 0 ] || CPU_CORES=1

	if [ "${TOTAL_MB}" -le 2048 ]; then
		INNODB_BUFFER_POOL_MB=$((TOTAL_MB * 45 / 100))
	else
		INNODB_BUFFER_POOL_MB=$((TOTAL_MB * 55 / 100))
	fi
	[ "${INNODB_BUFFER_POOL_MB}" -lt 256 ] && INNODB_BUFFER_POOL_MB=256

	INNODB_REDO_LOG_MB=$((INNODB_BUFFER_POOL_MB / 2))
	[ "${INNODB_REDO_LOG_MB}" -lt 128 ] && INNODB_REDO_LOG_MB=128
	[ "${INNODB_REDO_LOG_MB}" -gt 4096 ] && INNODB_REDO_LOG_MB=4096

	MAX_CONNECTIONS=$((TOTAL_MB / 8))
	[ "${MAX_CONNECTIONS}" -lt 100 ] && MAX_CONNECTIONS=100
	[ "${MAX_CONNECTIONS}" -gt 1000 ] && MAX_CONNECTIONS=1000

	THREAD_CACHE_SIZE=$((MAX_CONNECTIONS / 4))
	[ "${THREAD_CACHE_SIZE}" -lt 16 ] && THREAD_CACHE_SIZE=16
	[ "${THREAD_CACHE_SIZE}" -gt 128 ] && THREAD_CACHE_SIZE=128

	if [ "${TOTAL_MB}" -le 1536 ]; then
		TABLE_OPEN_CACHE=1024
		TMP_TABLE_MB=32
	elif [ "${TOTAL_MB}" -le 4096 ]; then
		TABLE_OPEN_CACHE=2048
		TMP_TABLE_MB=64
	else
		TABLE_OPEN_CACHE=4096
		TMP_TABLE_MB=128
	fi
	TABLE_DEFINITION_CACHE="${TABLE_OPEN_CACHE}"
	OPEN_FILES_LIMIT=$((TABLE_OPEN_CACHE * 4 + MAX_CONNECTIONS * 2))
	[ "${OPEN_FILES_LIMIT}" -lt 8192 ] && OPEN_FILES_LIMIT=8192

	log "Auto-sized MySQL (${TOTAL_MB}MB RAM, ${CPU_CORES} vCPU): buffer_pool=${INNODB_BUFFER_POOL_MB}M, redo_log=${INNODB_REDO_LOG_MB}M, max_connections=${MAX_CONNECTIONS}"
}

render_template() {
	SRC_TPL="$1"
	DEST_CONF="$2"
	SEP="$("${PRINTF:-printf}" '\001')"
	"${SED:-sed}" \
		-e "s${SEP}__TOTAL_MB__${SEP}${TOTAL_MB}${SEP}g" \
		-e "s${SEP}__CPU_CORES__${SEP}${CPU_CORES}${SEP}g" \
		-e "s${SEP}__MYSQL_PORT__${SEP}${MYSQL_PORT}${SEP}g" \
		-e "s${SEP}__MYSQL_BIND_ADDRESS__${SEP}${MYSQL_BIND_ADDRESS}${SEP}g" \
		-e "s${SEP}__MYSQL_USER__${SEP}${MYSQL_USER}${SEP}g" \
		-e "s${SEP}__BASEDIR__${SEP}${BASEDIR}${SEP}g" \
		-e "s${SEP}__DATADIR__${SEP}${DATADIR}${SEP}g" \
		-e "s${SEP}__MAX_CONNECTIONS__${SEP}${MAX_CONNECTIONS}${SEP}g" \
		-e "s${SEP}__THREAD_CACHE_SIZE__${SEP}${THREAD_CACHE_SIZE}${SEP}g" \
		-e "s${SEP}__TABLE_OPEN_CACHE__${SEP}${TABLE_OPEN_CACHE}${SEP}g" \
		-e "s${SEP}__TABLE_DEFINITION_CACHE__${SEP}${TABLE_DEFINITION_CACHE}${SEP}g" \
		-e "s${SEP}__OPEN_FILES_LIMIT__${SEP}${OPEN_FILES_LIMIT}${SEP}g" \
		-e "s${SEP}__INNODB_BUFFER_POOL_MB__${SEP}${INNODB_BUFFER_POOL_MB}${SEP}g" \
		-e "s${SEP}__INNODB_REDO_LOG_MB__${SEP}${INNODB_REDO_LOG_MB}${SEP}g" \
		-e "s${SEP}__TMP_TABLE_MB__${SEP}${TMP_TABLE_MB}${SEP}g" \
		-e "s${SEP}__SERVER_ID__${SEP}${SERVER_ID}${SEP}g" \
		"${SRC_TPL}" > "${DEST_CONF}"
}

configure_software() {
	resolve_auto_sizing
	log "Writing MySQL configuration (${CONFIG_FILE})"
	render_template "${TEMPLATE_DIR}/my.cnf.tpl" "${CONFIG_FILE}"

	if [ ! -d "${DATADIR}/mysql" ]; then
		"${RM:-rm}" -rf "${DATADIR:?}"/*
		log "Initializing MySQL system database in ${DATADIR}"
		"${MYSQL_BIN}" --defaults-file="${CONFIG_FILE}" --initialize-insecure --user="${MYSQL_USER}" --basedir="${BASEDIR}" --datadir="${DATADIR}" >/dev/null
	fi
}

apply_permissions() {
	"${CHOWN:-chown}" -R "${MYSQL_USER}:${MYSQL_GROUP}" "${DATADIR}" /var/log/mysql /run/mysqld
	"${CHMOD:-chmod}" 750 "${DATADIR}" /var/log/mysql
	"${CHOWN:-chown}" root:root "${CONFIG_FILE}"
	"${CHMOD:-chmod}" 644 "${CONFIG_FILE}"
}

register_services() {
	driver_register_services
	"${SYSTEMCTL:-systemctl}" daemon-reload
	"${RUN_SERVICE_COMMAND}" mysql enable || die "Failed to enable mysql service."
}

activate_services() {
        log "Starting MySQL service"
        if ! "${RUN_SERVICE_COMMAND}" mysql restart; then
                "${JOURNALCTL}" -u mysql.service -n 50 --no-pager >&2 || true
                die "MySQL failed to start."
        fi

        log "Hardening initial MySQL installation"
        CLIENT_BIN="$(command -v mysql 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/mysql')"
        "${CLIENT_BIN}" -u root --protocol=socket -e "INSTALL PLUGIN auth_socket SONAME 'auth_socket.so';" >/dev/null 2>&1 || true
        "${CLIENT_BIN}" -u root --protocol=socket <<EOF
ALTER USER 'root'@'localhost' IDENTIFIED WITH auth_socket;
DELETE FROM mysql.user WHERE User='';
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\_%';
FLUSH PRIVILEGES;
EOF

        if [ -n "${ROOT_PASSWORD}" ]; then
                ESC_PASS="$("${PRINTF:-printf}" '%s' "${ROOT_PASSWORD}" | "${SED:-sed}" "s/'/''/g")"
                "${CLIENT_BIN}" -u root --protocol=socket -e "ALTER USER 'root'@'localhost' IDENTIFIED WITH caching_sha2_password BY '${ESC_PASS}'; FLUSH PRIVILEGES;"
        fi
}

verify_installation() {
	log "Verifying MySQL installation"
	"${MYSQL_BIN}" --version
	"${RUN_SERVICE_COMMAND}" mysql is-active >/dev/null 2>&1 || die "mysql service is not active."
	CLIENT_BIN="$(command -v mysql 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/mysql')"
	"${CLIENT_BIN}" -u root --protocol=socket -e "SELECT VERSION() AS version, @@innodb_buffer_pool_size/1048576 AS buffer_pool_mb, @@max_connections AS max_connections;"
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

validate_arguments "$@"; check_environment; check_existing_installation; check_dependencies
prepare_environment; driver_acquire_software; driver_install_software
if [ "${BUILD_ONLY}" -eq 1 ] || [ "${CLIENT_ONLY}" -eq 1 ]; then
	/usr/bin/mysql --version
	exit 0
fi
configure_software; apply_permissions; register_services; activate_services; verify_installation

