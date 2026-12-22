#!/bin/sh
#: Name:        InstallPostgres.sh
#: Purpose:     Modular PostgreSQL pluggable installer orchestrator for The Wintersys
#:              Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        21/12/2026
#: Version:     1.0
#:
#: Usage:       InstallPostgres.sh [--driver nala|tarball|source] [--version VERSION] [OPTIONS]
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

UNAME="${UNAME:-$(command -v uname 2>/dev/null || "${PRINTF:-printf}" '/bin/uname')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
JOURNALCTL="${JOURNALCTL:-$(command -v journalctl 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/journalctl')}"

DRIVER="nala"
PG_VERSION=""
PG_PORT="5432"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0
SERVICE_NAME="postgresql"
PG_CONF="" 
PG_HBA=""
DOC_URL=""
BUILD_LOG=""


DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/postgres/drivers}"
TMP="/var/tmp/postgres-install-$$"

ARCH=""
PSQL_BIN=""
PG_ISREADY_BIN=""
RESOLVED_PG_MAJOR=""
usage() {
        "${CAT:-cat}" <<EOF
Usage: $0 [--driver nala|tarball|source] [--version VERSION] [OPTIONS]

Optional:
  --driver DRIVER         Installation backend: nala, tarball, source (default: nala)
  --version VERSION       PostgreSQL version (e.g. 17 or 18; required for source)
  --port PORT             PostgreSQL port (default: 5432)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  --client-only           Install PostgreSQL client utilities only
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
                                PG_VERSION="$2"
                                shift 2
                                ;;
                        --port)
                                [ "$#" -ge 2 ] || die "Missing port argument."
                                PG_PORT="$2"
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
                nala|tarball|source)
                        ;;
                *)
                        die "Unsupported driver: ${DRIVER} (expected: nala, tarball, source)"
                        ;;
        esac

        if [ -n "${PG_VERSION}" ]
        then
                case "${PG_VERSION}" in
                        *[!0-9.]*|.*|*.|*..*)
                                die "Invalid PostgreSQL version: ${PG_VERSION}"
                                ;;
                esac
        fi

        case "${PG_PORT}" in
                ""|*[!0-9]*|0*)
                        die "Invalid port: ${PG_PORT}"
                        ;;
        esac
        if [ "${#PG_PORT}" -gt 5 ] || [ "${PG_PORT}" -gt 65535 ]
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
                        # shellcheck disable=SC2086
                        "${NALA_WRAPPER}" install -y ${REQUIRED_PACKAGES} || die "Failed to install driver prerequisites"
                fi

                . "${DRIVER_FILE}"
        }

check_dependencies() {
        set -- "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${TR:-tr}" "${FIND:-find}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"
        if [ "${CLIENT_ONLY}" -eq 0 ]
        then
                set -- "$@" "${SYSTEMCTL:-systemctl}" "${GETENT}" "${ID:-id}" "${JOURNALCTL}"
        fi

        for CMD in "$@"
        do
                command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
        done

        driver_check_dependencies
}

check_existing_installation() {
        log "Checking for existing PostgreSQL installations (driver: ${DRIVER})"

        if [ "${CLIENT_ONLY}" -eq 0 ]
        then
                if "${SYSTEMCTL:-systemctl}" is-active --quiet "${SERVICE_NAME}.service" 2>/dev/null
                then
                        die "PostgreSQL service (${SERVICE_NAME}.service) is already running."
                fi
        fi

        driver_check_existing
}

prepare_environment() {
        "${MKDIR:-mkdir}" -p "${TMP}"
        "${CHMOD:-chmod}" 700 "${TMP}"
}

acquire_software() {
        driver_acquire_software
}

install_software() {
        driver_install_software
}

configure_software() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        log "Configuring PostgreSQL ${RESOLVED_PG_MAJOR} cluster"
        driver_configure_backend
}

apply_permissions() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        log "Applying PostgreSQL filesystem permissions"
        PG_CONF_DIR="/etc/postgresql/${RESOLVED_PG_MAJOR}/main"
        PG_DATA_DIR="${DATA_DIR:-/var/lib/postgresql/${RESOLVED_PG_MAJOR}/main}"

        if [ -d "${PG_CONF_DIR}" ]
        then
                "${CHOWN:-chown}" -R postgres:postgres "${PG_CONF_DIR}"
                "${CHMOD:-chmod}" 750 "${PG_CONF_DIR}"
        fi

        if [ -d "${PG_DATA_DIR}" ]
        then
                "${CHOWN:-chown}" -R postgres:postgres "${PG_DATA_DIR}"
                "${CHMOD:-chmod}" 700 "${PG_DATA_DIR}"
        fi
}

register_services() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        driver_register_services
        "${SYSTEMCTL:-systemctl}" daemon-reload
        "${SYSTEMCTL:-systemctl}" enable "${SERVICE_NAME}.service" || die "Failed to enable ${SERVICE_NAME}.service."
}

activate_services() {
        [ "${CLIENT_ONLY}" -eq 0 ] || return 0

        log "Starting PostgreSQL (${SERVICE_NAME}.service)"
        if ! "${SYSTEMCTL:-systemctl}" restart "${SERVICE_NAME}.service"
        then
                "${JOURNALCTL}" -u "${SERVICE_NAME}.service" -n 50 --no-pager >&2 || true
                die "PostgreSQL failed to start."
        fi
}

verify_installation() {
        log "Verifying PostgreSQL installation (driver: ${DRIVER})"
        "${PSQL_BIN}" --version

        if [ "${CLIENT_ONLY}" -eq 0 ]
        then
                "${SYSTEMCTL:-systemctl}" is-active --quiet "${SERVICE_NAME}.service" || die "PostgreSQL service (${SERVICE_NAME}) is not active."

                TRIES=0
                while [ "${TRIES}" -lt 10 ]
                do
                        if "${PG_ISREADY_BIN}" -h 127.0.0.1 -p "${PG_PORT}" >/dev/null 2>&1
                        then
                                break
                        fi
                        TRIES=$(( TRIES + 1 ))
                        sleep 1
                done

                "${PG_ISREADY_BIN}" -h 127.0.0.1 -p "${PG_PORT}" >/dev/null 2>&1 || die "PostgreSQL is not accepting connections on port ${PG_PORT}."
                "${PRINTF:-printf}" "PostgreSQL (%s) ready on %s:%s\n" "${DRIVER}" "${BIND_ADDRESS}" "${PG_PORT}"
        else
                "${PRINTF:-printf}" "PostgreSQL client (%s) ready.\n" "${DRIVER}"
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




