#!/bin/sh
#: Name:        InstallPostgres.sh
#: Purpose:     Modular PostgreSQL Server/Client pluggable installer orchestrator (nala + source)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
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
SU="${SU:-$(command -v su 2>/dev/null || "${PRINTF:-printf}" '/bin/su')}"
RUN_SERVICE_COMMAND="${RUN_SERVICE_COMMAND:-${HOME}/utilities/processing/RunServiceCommand.sh}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DRIVER_DIR="${DRIVER_DIR:-${SCRIPT_DIR}/drivers}"
TEMPLATE_DIR="${TEMPLATE_DIR:-${SCRIPT_DIR}/templates}"
MANIFEST_DIR="${MANIFEST_DIR:-${SCRIPT_DIR}/manifests}"

DRIVER="nala"
MANIFEST_FILE="${MANIFEST_DIR}/default.manifest"
PG_VERSION="auto"
PG_PORT=5432
PG_BIND_ADDRESS="0.0.0.0"
DATADIR="/var/lib/postgresql/data"
PG_USER="postgres"
PG_GROUP="postgres"
PG_LOCALE="C.UTF-8"
POSTGRES_PASSWORD=""
BUILD_ONLY=0
CLIENT_ONLY=0

UNIT="/etc/systemd/system/postgresql.service"
TMP="/var/tmp/postgresql-install-$$"
ARCH=""
PG_BIN_DIR="/usr/bin"
POSTGRES_BIN=""
INITDB_BIN=""
PSQL_BIN=""
CONFIG_DIR="/etc/postgresql"
CONFIG_FILE="${CONFIG_DIR}/postgresql.conf"
HBA_FILE="${CONFIG_DIR}/pg_hba.conf"
SERVICE_NAME="postgresql"

TOTAL_MB=1024
CPU_CORES=1
SHARED_BUFFERS_MB=256
EFFECTIVE_CACHE_MB=512
WORK_MEM_MB=4
MAINTENANCE_WORK_MEM_MB=64
WAL_BUFFERS_MB=8
MIN_WAL_MB=128
MAX_WAL_MB=512
MAX_CONNECTIONS=100
MAX_WORKERS=2
MAX_PARALLEL_GATHER=1

usage() {
	"${CAT:-cat}" <<EOF
Usage: $0 [--driver nala|source] [OPTIONS]
  --driver DRIVER         nala or source (default: nala)
  --manifest PATH         Manifest file (default: manifests/default.manifest)
  --version VERSION       auto / major (17, 18) for nala, or X.Y (e.g. 18.7) for source
  --port PORT             TCP port (default: DBPORT from runtime/database_configuration_settings.dat or 5432)
  --bind-address IP       Listen address (default: 0.0.0.0 -> * in postgresql.conf)
  --datadir PATH          Data directory (default: /var/lib/postgresql/data)
  --password PASS         Optional password for postgres superuser
  --client-only           Install PostgreSQL client (psql, pg_dump) only
  --build-only            Compile and stage binary release only (for upgrades)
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
			PG_VERSION)      PG_VERSION="${VAL}" ;;
			PG_PORT)         PG_PORT="${VAL}" ;;
			PG_BIND_ADDRESS) PG_BIND_ADDRESS="${VAL}" ;;
			PG_DATADIR)      DATADIR="${VAL}" ;;
			PG_USER)         PG_USER="${VAL}" ;;
			PG_GROUP)        PG_GROUP="${VAL}" ;;
			PG_LOCALE)       PG_LOCALE="${VAL}" ;;
		esac
	done < "${MANIFEST_FILE}"

	DB_CONF="${HOME}/runtime/database_configuration_settings.dat"
	if [ -r "${DB_CONF}" ]; then
		while IFS= read -r LINE || [ -n "${LINE}" ]; do
			case "${LINE}" in ""|\#*) continue ;; esac
			case "${LINE}" in *:*) ;; *) continue ;; esac
			KEY="${LINE%%:*}"
			VAL="${LINE#*:}"
			VAL="${VAL#\"}" ; VAL="${VAL%\"}"
			VAL="${VAL#\'}" ; VAL="${VAL%\'}"
			case "${KEY}" in
				DBPORT) [ -n "${VAL}" ] && PG_PORT="${VAL}" ;;
			esac
		done < "${DB_CONF}"
	fi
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
			--driver)       [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
			--manifest)     [ "$#" -ge 2 ] || die "Missing manifest"; MANIFEST_FILE="$2"; shift 2 ;;
			--version)      [ "$#" -ge 2 ] || die "Missing version"; PG_VERSION="$2"; shift 2 ;;
			--port)         [ "$#" -ge 2 ] || die "Missing port"; PG_PORT="$2"; shift 2 ;;
			--bind-address) [ "$#" -ge 2 ] || die "Missing bind-address"; PG_BIND_ADDRESS="$2"; shift 2 ;;
			--datadir)      [ "$#" -ge 2 ] || die "Missing datadir"; DATADIR="$2"; shift 2 ;;
			--password)     [ "$#" -ge 2 ] || die "Missing password"; POSTGRES_PASSWORD="$2"; shift 2 ;;
			--client-only)  CLIENT_ONLY=1; shift 1 ;;
			--build-only)   BUILD_ONLY=1; shift 1 ;;
			-h|--help)      usage; exit 0 ;;
			*)              usage >&2; die "Unknown argument: $1" ;;
		esac
	done

	case "${DRIVER}" in *[!a-zA-Z0-9_-]*|"") die "Invalid driver: ${DRIVER}" ;; esac
	if [ "${CLIENT_ONLY}" -eq 0 ]; then
		[ -r "${TEMPLATE_DIR}/postgresql.conf.tpl" ] || die "Missing template: ${TEMPLATE_DIR}/postgresql.conf.tpl"
		[ -r "${TEMPLATE_DIR}/pg_hba.conf.tpl" ] || die "Missing template: ${TEMPLATE_DIR}/pg_hba.conf.tpl"
	fi
	case "${PG_PORT}" in ""|*[!0-9]*|0*) die "Invalid port: ${PG_PORT}" ;; esac
	if [ "${#PG_PORT}" -gt 5 ] || [ "${PG_PORT}" -gt 65535 ]; then
		die "Port out of range"
	fi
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
	log "Checking existing installations (postgresql, driver: ${DRIVER}, client-only: ${CLIENT_ONLY})"
	if [ "${BUILD_ONLY}" -eq 0 ] && [ "${CLIENT_ONLY}" -eq 0 ]; then
		[ -x "${RUN_SERVICE_COMMAND}" ] || die "Missing service helper: ${RUN_SERVICE_COMMAND}"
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

	for CMD in "${GREP:-grep}" "${AWK:-awk}" "${SED:-sed}" "${SYSTEMCTL:-systemctl}" "${GETENT}" "${ID:-id}" "${GROUPADD}" "${USERADD}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}" "${LN:-ln}" "${RM:-rm}" "${WGET:-wget}" "${JOURNALCTL}" "${NPROC}" "${SU}"
	do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done

	driver_check_dependencies
}

prepare_environment() {
	"${MKDIR:-mkdir}" -p "${TMP}" && "${CHMOD:-chmod}" 700 "${TMP}"
	if [ "${CLIENT_ONLY}" -eq 0 ]; then
		"${GETENT}" group "${PG_GROUP}" >/dev/null 2>&1 || "${GROUPADD}" --system "${PG_GROUP}"
		"${ID:-id}" "${PG_USER}" >/dev/null 2>&1 || "${USERADD}" --system --gid "${PG_GROUP}" --home-dir /var/lib/postgresql --shell /bin/bash "${PG_USER}"
		"${MKDIR:-mkdir}" -p "${DATADIR}" "${CONFIG_DIR}" /var/log/postgresql /var/run/postgresql
		"${CHOWN:-chown}" -R "${PG_USER}:${PG_GROUP}" "${DATADIR}" "${CONFIG_DIR}" /var/log/postgresql /var/run/postgresql
		"${CHMOD:-chmod}" 700 "${DATADIR}"
		"${CHMOD:-chmod}" 750 /var/log/postgresql /var/run/postgresql
	fi
}

resolve_auto_sizing() {
	TOTAL_MB="$("${AWK:-awk}" '/^MemTotal:/ {printf "%d", $2 / 1024}' /proc/meminfo 2>/dev/null || true)"
	[ -n "${TOTAL_MB}" ] && [ "${TOTAL_MB}" -gt 0 ] || TOTAL_MB=1024

	CPU_CORES="$("${NPROC}" 2>/dev/null || "${PRINTF:-printf}" '1')"
	[ -n "${CPU_CORES}" ] && [ "${CPU_CORES}" -gt 0 ] || CPU_CORES=1

	SHARED_BUFFERS_MB=$((TOTAL_MB * 25 / 100))
	[ "${SHARED_BUFFERS_MB}" -lt 128 ] && SHARED_BUFFERS_MB=128

	EFFECTIVE_CACHE_MB=$((TOTAL_MB * 60 / 100))
	[ "${EFFECTIVE_CACHE_MB}" -lt 256 ] && EFFECTIVE_CACHE_MB=256

	MAX_CONNECTIONS=$((TOTAL_MB / 10))
	[ "${MAX_CONNECTIONS}" -lt 100 ] && MAX_CONNECTIONS=100
	[ "${MAX_CONNECTIONS}" -gt 500 ] && MAX_CONNECTIONS=500

	WORK_MEM_MB=$((TOTAL_MB / (MAX_CONNECTIONS * 2)))
	[ "${WORK_MEM_MB}" -lt 4 ] && WORK_MEM_MB=4
	[ "${WORK_MEM_MB}" -gt 64 ] && WORK_MEM_MB=64

	MAINTENANCE_WORK_MEM_MB=$((TOTAL_MB / 16))
	[ "${MAINTENANCE_WORK_MEM_MB}" -lt 64 ] && MAINTENANCE_WORK_MEM_MB=64
	[ "${MAINTENANCE_WORK_MEM_MB}" -gt 1024 ] && MAINTENANCE_WORK_MEM_MB=1024

	WAL_BUFFERS_MB=$((SHARED_BUFFERS_MB / 32))
	[ "${WAL_BUFFERS_MB}" -lt 4 ] && WAL_BUFFERS_MB=4
	[ "${WAL_BUFFERS_MB}" -gt 16 ] && WAL_BUFFERS_MB=16

	if [ "${TOTAL_MB}" -le 2048 ]; then
		MIN_WAL_MB=128
		MAX_WAL_MB=512
	else
		MIN_WAL_MB=256
		MAX_WAL_MB=1024
	fi

	MAX_WORKERS="${CPU_CORES}"
	[ "${MAX_WORKERS}" -lt 2 ] && MAX_WORKERS=2
	[ "${MAX_WORKERS}" -gt 8 ] && MAX_WORKERS=8

	MAX_PARALLEL_GATHER=$((CPU_CORES / 2))
	[ "${MAX_PARALLEL_GATHER}" -lt 1 ] && MAX_PARALLEL_GATHER=1
	[ "${MAX_PARALLEL_GATHER}" -gt 4 ] && MAX_PARALLEL_GATHER=4

	log "Auto-sized PostgreSQL (${TOTAL_MB}MB RAM, ${CPU_CORES} vCPU): shared_buffers=${SHARED_BUFFERS_MB}MB, effective_cache=${EFFECTIVE_CACHE_MB}MB, max_connections=${MAX_CONNECTIONS}"
}

render_template() {
	SRC_TPL="$1"
	DEST_CONF="$2"
	SEP="$("${PRINTF:-printf}" '\001')"
	"${SED:-sed}" \
		-e "s${SEP}__TOTAL_MB__${SEP}${TOTAL_MB}${SEP}g" \
		-e "s${SEP}__CPU_CORES__${SEP}${CPU_CORES}${SEP}g" \
		-e "s${SEP}__PG_BIND_ADDRESS__${SEP}${LISTEN_ADDR}${SEP}g" \
		-e "s${SEP}__PG_PORT__${SEP}${PG_PORT}${SEP}g" \
		-e "s${SEP}__MAX_CONNECTIONS__${SEP}${MAX_CONNECTIONS}${SEP}g" \
		-e "s${SEP}__SHARED_BUFFERS_MB__${SEP}${SHARED_BUFFERS_MB}${SEP}g" \
		-e "s${SEP}__EFFECTIVE_CACHE_MB__${SEP}${EFFECTIVE_CACHE_MB}${SEP}g" \
		-e "s${SEP}__WORK_MEM_MB__${SEP}${WORK_MEM_MB}${SEP}g" \
		-e "s${SEP}__MAINTENANCE_WORK_MEM_MB__${SEP}${MAINTENANCE_WORK_MEM_MB}${SEP}g" \
		-e "s${SEP}__WAL_BUFFERS_MB__${SEP}${WAL_BUFFERS_MB}${SEP}g" \
		-e "s${SEP}__MIN_WAL_MB__${SEP}${MIN_WAL_MB}${SEP}g" \
		-e "s${SEP}__MAX_WAL_MB__${SEP}${MAX_WAL_MB}${SEP}g" \
		-e "s${SEP}__MAX_WORKERS__${SEP}${MAX_WORKERS}${SEP}g" \
		-e "s${SEP}__MAX_PARALLEL_GATHER__${SEP}${MAX_PARALLEL_GATHER}${SEP}g" \
		"${SRC_TPL}" > "${DEST_CONF}"
}

configure_software() {
	resolve_auto_sizing

	if [ "${PG_BIND_ADDRESS}" = "0.0.0.0" ]; then
		LISTEN_ADDR="*"
	elif [ "${PG_BIND_ADDRESS}" = "127.0.0.1" ] || [ "${PG_BIND_ADDRESS}" = "localhost" ]; then
		LISTEN_ADDR="127.0.0.1"
	else
		LISTEN_ADDR="127.0.0.1,${PG_BIND_ADDRESS}"
	fi

	if [ ! -f "${DATADIR}/PG_VERSION" ]; then
		"${RM:-rm}" -rf "${DATADIR:?}"/*
		log "Initializing PostgreSQL cluster in ${DATADIR}"
		"${SU}" - "${PG_USER}" -c "\"${INITDB_BIN}\" -D \"${DATADIR}\" --encoding=UTF8 --locale=\"${PG_LOCALE}\" --auth-local=peer --auth-host=scram-sha-256" >/dev/null
	fi

	if [ ! -f "${DATADIR}/server.crt" ] && command -v openssl >/dev/null 2>&1; then
		openssl req -new -x509 -days 3650 -nodes -subj "/CN=postgres" \
			-keyout "${DATADIR}/server.key" \
			-out "${DATADIR}/server.crt" >/dev/null 2>&1
		"${CHOWN:-chown}" "${PG_USER}:${PG_GROUP}" "${DATADIR}/server.key" "${DATADIR}/server.crt"
		"${CHMOD:-chmod}" 600 "${DATADIR}/server.key"
		"${CHMOD:-chmod}" 644 "${DATADIR}/server.crt"
	fi

	log "Writing PostgreSQL configuration (${CONFIG_FILE} & ${HBA_FILE})"
	render_template "${TEMPLATE_DIR}/postgresql.conf.tpl" "${CONFIG_FILE}"
	render_template "${TEMPLATE_DIR}/pg_hba.conf.tpl" "${HBA_FILE}"

	if [ "${DRIVER}" = "nala" ]; then
		[ -f "${CONFIG_DIR}/pg_ident.conf" ] || "${TOUCH:-touch}" "${CONFIG_DIR}/pg_ident.conf"
		"${CAT:-cat}" >> "${CONFIG_FILE}" <<EOF

# Debian/Ubuntu pg_ctlcluster required cluster paths
data_directory = '${DATADIR}'
hba_file = '${HBA_FILE}'
ident_file = '${CONFIG_DIR}/pg_ident.conf'
external_pid_file = '/var/run/postgresql/${INSTALLED_MAJOR}-main.pid'
EOF
	else
		"${PRINTF:-printf}" "\nhba_file = '%s'\n" "${HBA_FILE}" >> "${CONFIG_FILE}"
	fi
}

apply_permissions() {
	"${CHOWN:-chown}" -R "${PG_USER}:${PG_GROUP}" "${DATADIR}" "${CONFIG_DIR}" /var/log/postgresql /var/run/postgresql
	"${CHMOD:-chmod}" 700 "${DATADIR}"
	"${CHMOD:-chmod}" 750 "${CONFIG_DIR}" /var/log/postgresql /var/run/postgresql
	"${CHMOD:-chmod}" 640 "${CONFIG_FILE}" "${HBA_FILE}"
}

register_services() {
	driver_register_services
	"${SYSTEMCTL:-systemctl}" daemon-reload
	"${RUN_SERVICE_COMMAND}" "${SERVICE_NAME}" enable || die "Failed to enable ${SERVICE_NAME} service."
}

activate_services() {
	log "Starting PostgreSQL service (${SERVICE_NAME})"
	if ! "${RUN_SERVICE_COMMAND}" "${SERVICE_NAME}" restart; then
		"${JOURNALCTL}" -u "${SERVICE_NAME}.service" -n 50 --no-pager >&2 || true
		die "PostgreSQL failed to start."
	fi

	if [ -n "${POSTGRES_PASSWORD}" ]; then
		ESC_PASS="$("${PRINTF:-printf}" '%s' "${POSTGRES_PASSWORD}" | "${SED:-sed}" "s/'/''/g")"
		"${SU}" - "${PG_USER}" -c "\"${PSQL_BIN}\" -h /var/run/postgresql -p \"${PG_PORT}\" -c \"ALTER USER postgres WITH PASSWORD '${ESC_PASS}';\"" >/dev/null
	fi
}

verify_installation() {
	log "Verifying PostgreSQL installation"
	"${POSTGRES_BIN}" --version
	"${RUN_SERVICE_COMMAND}" "${SERVICE_NAME}" is-active >/dev/null 2>&1 || die "${SERVICE_NAME} service is not active."
	"${SU}" - "${PG_USER}" -c "\"${PSQL_BIN}\" -h /var/run/postgresql -p \"${PG_PORT}\" -c \"SELECT version(), current_setting('shared_buffers') AS shared_buffers, current_setting('max_connections') AS max_connections;\""
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

validate_arguments "$@"; check_environment; check_existing_installation; check_dependencies
prepare_environment; driver_acquire_software; driver_install_software
if [ "${BUILD_ONLY}" -eq 1 ] || [ "${CLIENT_ONLY}" -eq 1 ]; then
	"${PSQL_BIN}" --version
	exit 0
fi
configure_software; apply_permissions; register_services; activate_services; verify_installation






