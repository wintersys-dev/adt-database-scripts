#!/bin/sh
#: Name:        InstallPostgres.sh
#: Purpose:     Modular PostgreSQL pluggable installer orchestrator for The Wintersys
#:              Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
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

DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/postgres/drivers}"
TMP="${HOME}/runtime/tmp/postgres-install-$$"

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



