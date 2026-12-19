#!/bin/sh
#: Name:        source.sh
#: Purpose:     Modular PostgreSQL source compilation driver for installing and configuring
#:              PostgreSQL in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/postgres_drivers/source.sh"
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

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
MAKE="${MAKE:-$(command -v make 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/make')}"
CC="${CC:-$(command -v gcc 2>/dev/null || command -v cc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/gcc')}"
NPROC="${NPROC:-$(command -v nproc 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/nproc')}"
USERADD="${USERADD:-$(command -v useradd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/useradd')}"
GROUPADD="${GROUPADD:-$(command -v groupadd 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/groupadd')}"
GETENT="${GETENT:-$(command -v getent 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/getent')}"
SU="${SU:-$(command -v su 2>/dev/null || "${PRINTF:-printf}" '/bin/su')}"
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"

BASE="/opt/postgresql"
RELEASES="${BASE}/releases"
CURRENT="${BASE}/current"
DATA_DIR="/usr/local/pgsql/data"
PG_USER="postgres"
SERVICE_NAME="postgresql"

# Browser-proof URL assembly
PG_SCHEME="https"
FTP_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "ftp" "postgresql" "org")
DOCS_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "www" "postgresql" "org")

RESOLVED_PG_MAJOR=""
RESOLVED_PG_FULL=""
RELEASE_DIR=""
PG_BIN=""
PSQL_BIN=""
PG_ISREADY_BIN=""
ARCHIVE=""
SRC_DIR=""
BUILD_JOBS="1"

# ==================================================
# Dependency & build-tool checks
# ==================================================

driver_check_dependencies() {
	[ -n "${PG_VERSION:-}" ] || die "--version is required for --driver source (e.g. 17.4 or 18.1)"

	for CMD in "${WGET:-wget}" "${TAR:-tar}" "${SHA256SUM:-sha256sum}" "$MAKE" "$CC" "$NPROC" "$USERADD" "$GROUPADD" "$GETENT" "$SU" "$LDCONFIG" "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${LN:-ln}"; do
		command -v "$CMD" >/dev/null 2>&1 || die "Missing build/system dependency: $CMD"
	done

	RESOLVED_PG_FULL="$PG_VERSION"
	RESOLVED_PG_MAJOR="$("${PRINTF:-printf}" '%s' "$RESOLVED_PG_FULL" | "${CUT:-cut}" -d. -f1)"

	RELEASE_DIR="${RELEASES}/postgresql-${RESOLVED_PG_FULL}"
	PG_BIN="${CURRENT}/bin"
	PSQL_BIN="/usr/bin/psql"
	PG_ISREADY_BIN="/usr/bin/pg_isready"

	# Calculate RAM-safe parallel make jobs (cap at 1 job per 512 MB RAM)
	CPU_COUNT="$("$NPROC")"
	MEM_KB="$("${AWK:-awk}" '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || "${PRINTF:-printf}" '1048576')"
	MAX_RAM_JOBS=$(( MEM_KB / 524288 ))
	[ "$MAX_RAM_JOBS" -ge 1 ] || MAX_RAM_JOBS=1

	if [ "$CPU_COUNT" -le "$MAX_RAM_JOBS" ]; then
		BUILD_JOBS="$CPU_COUNT"
	else
		BUILD_JOBS="$MAX_RAM_JOBS"
	fi
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
	[ ! -d "$RELEASE_DIR" ] || die "Existing release directory: $RELEASE_DIR"
}
