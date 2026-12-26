#!/bin/sh
#: Name:        UpgradeMariaDB.sh
#: Purpose:     Staged binary upgrade for MariaDB (tarball & source builds) with automatic rollback
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.2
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

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUN_SERVICE_COMMAND="${RUN_SERVICE_COMMAND:-${HOME}/utilities/processing/RunServiceCommand.sh}"
DRIVER="tarball"
TARGET_VERSION=""

die() { "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2; exit 1; }
log() { "${PRINTF:-printf}" "\n==> %s\n" "$*"; }

while [ "$#" -gt 0 ]; do
	case "$1" in
		--driver)  [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
		--version) [ "$#" -ge 2 ] || die "Missing version"; TARGET_VERSION="$2"; shift 2 ;;
		*)         die "Unknown argument: $1" ;;
	esac
done

[ "$("${ID:-id}" -u)" -eq 0 ] || die "Run as root."
[ -n "${TARGET_VERSION}" ] || die "--version X.Y.Z is required"
[ -L /opt/mariadb/current ] || die "No /opt/mariadb/current symlink found (use nala upgrade for package installs)"

PREV_RELEASE="$(readlink -f /opt/mariadb/current)"
log "Staging MariaDB ${TARGET_VERSION} via --driver ${DRIVER} (--build-only)"
"${SCRIPT_DIR}/InstallMariaDB.sh" --driver "${DRIVER}" --version "${TARGET_VERSION}" --build-only

log "Restarting MariaDB on staged release ${TARGET_VERSION}"
if ! "${RUN_SERVICE_COMMAND}" mariadb restart; then
	log "Restart failed; rolling back /opt/mariadb/current to ${PREV_RELEASE}"
	"${LN:-ln}" -sfn "${PREV_RELEASE}" /opt/mariadb/current
	"${RUN_SERVICE_COMMAND}" mariadb restart || true
	die "MariaDB upgrade failed and was rolled back."
fi

log "Running mariadb-upgrade"
/usr/bin/mariadb-upgrade --silent || true
/usr/sbin/mariadbd --version

