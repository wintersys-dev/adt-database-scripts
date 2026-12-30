#!/bin/sh
#: Name:        InstallMariaDB.sh
#: Purpose:     Modular MariaDB Server/Client pluggable installer orchestrator (nala + tarball + source)
#: Author:      Peter Winter
#: Date:        26/12/2026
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
MARIADB_VERSION="auto"
MARIADB_PORT=3306
MARIADB_BIND_ADDRESS="0.0.0.0"
DATADIR="/var/lib/mysql"
MARIADB_USER="mysql"
MARIADB_GROUP="mysql"
SERVER_ID=1
ROOT_PASSWORD=""
BUILD_ONLY=0
CLIENT_ONLY=0

UNIT="/etc/systemd/system/mariadb.service"
TMP="/var/tmp/mariadb-install-$$"
ARCH=""
BASEDIR="/usr"
MARIADB_BIN="/usr/sbin/mariadbd"
CONFIG_FILE="/etc/mysql/my.cnf"

TOTAL_MB=1024
CPU_CORES=1
INNODB_BUFFER_POOL_MB=384
INNODB_LOG_FILE_MB=96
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
  --version VERSION       auto (nala) or X.Y.Z (e.g. 11.4.14 / 11.8.10)
  --port PORT             TCP port (default: 3306)
  --bind-address IP       Bind address (default: 0.0.0.0)
  --datadir PATH          Data directory (default: /var/lib/mysql)
  --server-id ID          Replication server-id (default: 1)
  --root-password PASS    Optional initial root password (unix_socket enabled by default)
  --client-only           Install MariaDB client utilities only (skip server daemon)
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
			MARIADB_VERSION)      MARIADB_VERSION="${VAL}" ;;
			MARIADB_PORT)         MARIADB_PORT="${VAL}" ;;
			MARIADB_BIND_ADDRESS) MARIADB_BIND_ADDRESS="${VAL}" ;;
			MARIADB_DATADIR)      DATADIR="${VAL}" ;;
			MARIADB_USER)         MARIADB_USER="${VAL}" ;;
			MARIADB_GROUP)        MARIADB_GROUP="${VAL}" ;;
			MARIADB_SERVER_ID)    SERVER_ID="${VAL}" ;;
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
			--version)       [ "$#" -ge 2 ] || die "Missing version"; MARIADB_VERSION="$2"; shift 2 ;;
			--port)          [ "$#" -ge 2 ] || die "Missing port"; MARIADB_PORT="$2"; shift 2 ;;
			--bind-address)  [ "$#" -ge 2 ] || die "Missing bind-address"; MARIADB_BIND_ADDRESS="$2"; shift 2 ;;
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
	case "${MARIADB_PORT}" in ""|*[!0-9]*|0*) die "Invalid port: ${MARIADB_PORT}" ;; esac
	[ "${#MARIADB_PORT}" -gt 5 ] || [ "${MARIADB_PORT}" -gt 65535 ] && die "Port out of range"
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
	log "Checking existing installations (mariadb, driver: ${DRIVER}, client-only: ${CLIENT_ONLY})"
	if [ "${BUILD_ONLY}" -eq 0 ] && [ "${CLIENT_ONLY}" -eq 0 ]; then
		[ -x "${RUN_SERVICE_COMMAND}" ] || die "Missing service helper: ${RUN_SERVICE_COMMAND}"
		[ ! -x "${MARIADB_BIN}" ] || die "MariaDB is already installed at ${MARIADB_BIN}."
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
		"${GETENT}" group "${MARIADB_GROUP}" >/dev/null 2>&1 || "${GROUPADD}" --system "${MARIADB_GROUP}"
		"${ID:-id}" "${MARIADB_USER}" >/dev/null 2>&1 || "${USERADD}" --system --gid "${MARIADB_GROUP}" --home-dir "${DATADIR}" --shell /usr/sbin/nologin "${MARIADB_USER}"
		"${MKDIR:-mkdir}" -p "${DATADIR}" /etc/mysql /etc/mysql/mariadb.conf.d /var/log/mysql /run/mysqld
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

	INNODB_LOG_FILE_MB=$((INNODB_BUFFER_POOL_MB / 4))
	[ "${INNODB_LOG_FILE_MB}" -lt 64 ] && INNODB_LOG_FILE_MB=64
	[ "${INNODB_LOG_FILE_MB}" -gt 2048 ] && INNODB_LOG_FILE_MB=2048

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

	log "Auto-sized MariaDB (${TOTAL_MB}MB RAM, ${CPU_CORES} vCPU): buffer_pool=${INNODB_BUFFER_POOL_MB}M, log_file=${INNODB_LOG_FILE_MB}M, max_connections=${MAX_CONNECTIONS}"
}

render_template() {
	SRC_TPL="$1"
	DEST_CONF="$2"
	SEP="$("${PRINTF:-printf}" '\001')"
	"${SED:-sed}" \
		-e "s${SEP}__TOTAL_MB__${SEP}${TOTAL_MB}${SEP}g" \
		-e "s${SEP}__CPU_CORES__${SEP}${CPU_CORES}${SEP}g" \
		-e "s${SEP}__MARIADB_PORT__${SEP}${MARIADB_PORT}${SEP}g" \
		-e "s${SEP}__MARIADB_BIND_ADDRESS__${SEP}${MARIADB_BIND_ADDRESS}${SEP}g" \
		-e "s${SEP}__MARIADB_USER__${SEP}${MARIADB_USER}${SEP}g" \
		-e "s${SEP}__BASEDIR__${SEP}${BASEDIR}${SEP}g" \
		-e "s${SEP}__DATADIR__${SEP}${DATADIR}${SEP}g" \
		-e "s${SEP}__MAX_CONNECTIONS__${SEP}${MAX_CONNECTIONS}${SEP}g" \
		-e "s${SEP}__THREAD_CACHE_SIZE__${SEP}${THREAD_CACHE_SIZE}${SEP}g" \
		-e "s${SEP}__TABLE_OPEN_CACHE__${SEP}${TABLE_OPEN_CACHE}${SEP}g" \
		-e "s${SEP}__TABLE_DEFINITION_CACHE__${SEP}${TABLE_DEFINITION_CACHE}${SEP}g" \
		-e "s${SEP}__OPEN_FILES_LIMIT__${SEP}${OPEN_FILES_LIMIT}${SEP}g" \
		-e "s${SEP}__INNODB_BUFFER_POOL_MB__${SEP}${INNODB_BUFFER_POOL_MB}${SEP}g" \
		-e "s${SEP}__INNODB_LOG_FILE_MB__${SEP}${INNODB_LOG_FILE_MB}${SEP}g" \
		-e "s${SEP}__TMP_TABLE_MB__${SEP}${TMP_TABLE_MB}${SEP}g" \
		-e "s${SEP}__SERVER_ID__${SEP}${SERVER_ID}${SEP}g" \
		"${SRC_TPL}" > "${DEST_CONF}"
}

configure_software() {
	resolve_auto_sizing
	log "Writing MariaDB configuration (${CONFIG_FILE})"
	render_template "${TEMPLATE_DIR}/my.cnf.tpl" "${CONFIG_FILE}"

	if [ ! -d "${DATADIR}/mysql" ]; then
		log "Initializing MariaDB system database in ${DATADIR}"
		INIT_BIN="$(command -v mariadb-install-db 2>/dev/null || "${PRINTF:-printf}" '%s/scripts/mariadb-install-db' "${BASEDIR}")"
		[ -x "${INIT_BIN}" ] || die "Missing mariadb-install-db binary"
		"${INIT_BIN}" --user="${MARIADB_USER}" --basedir="${BASEDIR}" --datadir="${DATADIR}" >/dev/null
	fi
}

apply_permissions() {
	"${CHOWN:-chown}" -R "${MARIADB_USER}:${MARIADB_GROUP}" "${DATADIR}" /var/log/mysql /run/mysqld
	"${CHMOD:-chmod}" 750 "${DATADIR}" /var/log/mysql
	"${CHOWN:-chown}" root:root "${CONFIG_FILE}"
	"${CHMOD:-chmod}" 644 "${CONFIG_FILE}"
}

register_services() {
	driver_register_services
	"${SYSTEMCTL:-systemctl}" daemon-reload
	"${RUN_SERVICE_COMMAND}" mariadb enable || die "Failed to enable mariadb service."
}

activate_services() {
	log "Starting MariaDB service"
	if ! "${RUN_SERVICE_COMMAND}" mariadb restart; then
		"${JOURNALCTL}" -u mariadb.service -n 50 --no-pager >&2 || true
		die "MariaDB failed to start."
	fi

	log "Hardening initial MariaDB installation"
	CLIENT_BIN="$(command -v mariadb 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/mariadb')"
	"${CLIENT_BIN}" -u root <<EOF
DELETE FROM mysql.global_priv WHERE User='';
DELETE FROM mysql.global_priv WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\_%';
FLUSH PRIVILEGES;
EOF

	if [ -n "${ROOT_PASSWORD}" ]; then
		ESC_PASS="$("${PRINTF:-printf}" '%s' "${ROOT_PASSWORD}" | "${SED:-sed}" "s/'/''/g")"
		"${CLIENT_BIN}" -u root -e "ALTER USER 'root'@'localhost' IDENTIFIED VIA mysql_native_password USING PASSWORD('${ESC_PASS}') OR unix_socket; FLUSH PRIVILEGES;"
	fi
}

verify_installation() {
	log "Verifying MariaDB installation"
	"${MARIADB_BIN}" --version
	"${RUN_SERVICE_COMMAND}" mariadb is-active >/dev/null 2>&1 || die "mariadb service is not active."
	CLIENT_BIN="$(command -v mariadb 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/mariadb')"
	"${CLIENT_BIN}" -u root -e "SELECT VERSION() AS version, @@innodb_buffer_pool_size/1048576 AS buffer_pool_mb, @@max_connections AS max_connections;"
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

validate_arguments "$@"; check_environment; check_existing_installation; check_dependencies
prepare_environment; driver_acquire_software; driver_install_software
if [ "${BUILD_ONLY}" -eq 1 ] || [ "${CLIENT_ONLY}" -eq 1 ]; then
	/usr/bin/mariadb --version
	exit 0
fi
configure_software; apply_permissions; register_services; activate_services; verify_installation


