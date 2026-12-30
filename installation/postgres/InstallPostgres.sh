#!/bin/sh
#: Name:        InstallPostgres.sh
#: Purpose:     Modular PostgreSQL Server/Client binary installer (nala + source).
#:              Skips installation cleanly if binaries are already present (Golden Image fast-path).
#: Author:      Peter Winter
#: Date:        30/12/2026
#: Version:     3.0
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
NPROC="${NPROC:-$(command -v nproc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/nproc')}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DRIVER_DIR="${DRIVER_DIR:-${SCRIPT_DIR}/drivers}"
MANIFEST_DIR="${MANIFEST_DIR:-${SCRIPT_DIR}/manifests}"

DRIVER="nala"
MANIFEST_FILE="${MANIFEST_DIR}/default.manifest"
PG_VERSION="auto"
DATADIR="/var/lib/postgresql/data"
PG_USER="postgres"
PG_GROUP="postgres"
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
INSTALLED_MAJOR=""

die() { "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2; exit 1; }
log() { "${PRINTF:-printf}" "\n==> %s\n" "$*"; }
cleanup() { [ -n "${TMP:-}" ] && [ -d "${TMP}" ] && "${RM:-rm}" -rf "${TMP}"; }


detect_existing_binaries() {
	EXISTING_POSTGRES="$(command -v postgres 2>/dev/null || "${FIND:-find}" /usr/lib/postgresql /usr/local/pgsql /usr/local -maxdepth 3 -type f -name postgres 2>/dev/null | sort -V | tail -n 1 || true)"
	EXISTING_PSQL="$(command -v psql 2>/dev/null || "${FIND:-find}" /usr/lib/postgresql /usr/local/pgsql /usr/local -maxdepth 3 -type f -name psql 2>/dev/null | sort -V | tail -n 1 || true)"
}


load_manifest_defaults() {
	[ -r "${MANIFEST_FILE}" ] || return 0
	while IFS= read -r LINE || [ -n "${LINE}" ]; do
		case "${LINE}" in ""|\#*) continue ;; esac
		KEY="${LINE%%=*}"
		VAL="${LINE#*=}"
		case "${KEY}" in
			PG_VERSION)  PG_VERSION="${VAL}" ;;
			PG_DATADIR)  DATADIR="${VAL}" ;;
			PG_USER)     PG_USER="${VAL}" ;;
			PG_GROUP)    PG_GROUP="${VAL}" ;;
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
			--driver)       [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
			--manifest)     [ "$#" -ge 2 ] || die "Missing manifest"; MANIFEST_FILE="$2"; shift 2 ;;
			--version)      [ "$#" -ge 2 ] || die "Missing version"; PG_VERSION="$2"; shift 2 ;;
			--datadir)      [ "$#" -ge 2 ] || die "Missing datadir"; DATADIR="$2"; shift 2 ;;
			--port|--bind-address|--password)
			                [ "$#" -ge 2 ] || die "Missing value for $1"; shift 2 ;;
			--client-only)  CLIENT_ONLY=1; shift 1 ;;
			--build-only)   BUILD_ONLY=1; shift 1 ;;
			-h|--help)      "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-; exit 0 ;;
			*)              die "Unknown argument: $1" ;;
		esac
	done

	case "${DRIVER}" in *[!a-zA-Z0-9_-]*|"") die "Invalid driver: ${DRIVER}" ;; esac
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
	detect_existing_binaries
	if [ "${BUILD_ONLY}" -eq 0 ]; then
		if [ "${CLIENT_ONLY}" -eq 1 ] && [ -n "${EXISTING_PSQL}" ] && [ -x "${EXISTING_PSQL}" ]; then
			log "PostgreSQL client already installed at ${EXISTING_PSQL}; skipping binary install."
			exit 0
		elif [ "${CLIENT_ONLY}" -eq 0 ] && [ -n "${EXISTING_POSTGRES}" ] && [ -x "${EXISTING_POSTGRES}" ]; then
			log "PostgreSQL server already installed at ${EXISTING_POSTGRES}; skipping binary install."
			exec "${SCRIPT_DIR}/ConfigurePostgres.sh" "$@"
		fi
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

	for CMD in "${GREP:-grep}" "${AWK:-awk}" "${SED:-sed}" "${GETENT}" "${ID:-id}" "${GROUPADD}" "${USERADD}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}" "${LN:-ln}" "${RM:-rm}" "${WGET:-wget}" "${NPROC}"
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

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

validate_arguments "$@"
check_environment
check_existing_installation "$@"
check_dependencies
prepare_environment
driver_acquire_software
driver_install_software

if [ "${CLIENT_ONLY}" -eq 0 ]; then
	driver_register_services
fi

"${PSQL_BIN}" --version

if [ "${BUILD_ONLY}" -eq 0 ] && [ "${CLIENT_ONLY}" -eq 0 ]; then
	"${SCRIPT_DIR}/ConfigurePostgres.sh" "$@"
fi
