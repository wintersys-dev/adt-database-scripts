#!/bin/sh
#: Name:        InstallMariaDB.sh
#: Purpose:     Modular MariaDB Server/Client binary installer (nala + tarball + source).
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
MARIADB_VERSION="auto"
DATADIR="/var/lib/mysql"
MARIADB_USER="mysql"
MARIADB_GROUP="mysql"
BUILD_ONLY=0
CLIENT_ONLY=0

UNIT="/etc/systemd/system/mariadb.service"
TMP="/var/tmp/mariadb-install-$$"
ARCH=""
BASEDIR="/usr"
MARIADB_BIN="/usr/sbin/mariadbd"
MARIADB_CLIENT_BIN="/usr/bin/mariadb"
CONFIG_FILE="/etc/mysql/my.cnf"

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
			MARIADB_VERSION) MARIADB_VERSION="${VAL}" ;;
			MARIADB_DATADIR) DATADIR="${VAL}" ;;
			MARIADB_USER)    MARIADB_USER="${VAL}" ;;
			MARIADB_GROUP)   MARIADB_GROUP="${VAL}" ;;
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
			--datadir)       [ "$#" -ge 2 ] || die "Missing datadir"; DATADIR="$2"; shift 2 ;;
			--port|--bind-address|--server-id|--root-password)
			                 [ "$#" -ge 2 ] || die "Missing value for $1"; shift 2 ;;
			--client-only)   CLIENT_ONLY=1; shift 1 ;;
			--build-only)    BUILD_ONLY=1; shift 1 ;;
			-h|--help)       "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-; exit 0 ;;
			*)               die "Unknown argument: $1" ;;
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
	log "Checking existing installations (mariadb, driver: ${DRIVER}, client-only: ${CLIENT_ONLY})"

		if [ "${BUILD_ONLY}" -eq 0 ]; then
		if [ "${CLIENT_ONLY}" -eq 1 ] && [ -x "${MARIADB_CLIENT_BIN}" ]; then
			if ! "${MARIADB_CLIENT_BIN}" --version 2>/dev/null | "${GREP:-grep}" -qi "MariaDB"; then
				die "Found non-MariaDB client at ${MARIADB_CLIENT_BIN}. Boot a MariaDB golden snapshot or switch DATABASEINSTALLATIONTYPE."
			fi
			log "MariaDB client already installed at ${MARIADB_CLIENT_BIN}; skipping binary install."
			exit 0
		elif [ "${CLIENT_ONLY}" -eq 0 ] && [ -x "${MARIADB_BIN}" ]; then
			if ! "${MARIADB_BIN}" --version 2>/dev/null | "${GREP:-grep}" -qi "MariaDB"; then
				die "Found non-MariaDB server at ${MARIADB_BIN}. Boot a MariaDB golden snapshot or switch DATABASEINSTALLATIONTYPE."
			fi
			log "MariaDB server already installed at ${MARIADB_BIN}; skipping binary install."
			exec "${SCRIPT_DIR}/ConfigureMariaDB.sh" "$@"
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
		"${GETENT}" group "${MARIADB_GROUP}" >/dev/null 2>&1 || "${GROUPADD}" --system "${MARIADB_GROUP}"
		"${ID:-id}" "${MARIADB_USER}" >/dev/null 2>&1 || "${USERADD}" --system --gid "${MARIADB_GROUP}" --home-dir "${DATADIR}" --shell /usr/sbin/nologin "${MARIADB_USER}"
		"${MKDIR:-mkdir}" -p "${DATADIR}" /etc/mysql /etc/mysql/mariadb.conf.d /var/log/mysql /run/mysqld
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

"${MARIADB_CLIENT_BIN}" --version

if [ "${BUILD_ONLY}" -eq 0 ] && [ "${CLIENT_ONLY}" -eq 0 ]; then
	"${SCRIPT_DIR}/ConfigureMariaDB.sh" "$@"
fi


