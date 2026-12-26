#!/bin/sh
#: Name:        AutoUpgradeMariaDB.sh
#: Purpose:     Checks upstream MariaDB releases, performs staged upgrades via
#:              UpgradeMariaDB.sh, prunes old releases, and sends email alerts.
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.0
#:
#: Usage:       AutoUpgradeMariaDB.sh [--driver tarball|source] [--branch X.Y] [--keep N]
#:
#: Example Cron Entry:
#:   15 4 * * 0 /root/installation/mariadb/AutoUpgradeMariaDB.sh --driver tarball --keep 3 >/var/log/mariadb-autoupgrade.log 2>&1
#: 15 4 * * 0 /home/YOUR_HOMEDIR/installation/mariadb/AutoUpgradeMariaDB.sh --driver source --keep 3 >/var/log/mariadb-autoupgrade.log 2>&1
set -eu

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

DRIVER="tarball"
TARGET_BRANCH=""
KEEP_RELEASES=3
MARIADB_BIN="/usr/sbin/mariadbd"
RELEASES_DIR="/opt/mariadb/releases"
CURRENT_LINK="/opt/mariadb/current"
UPGRADE_SCRIPT="${UPGRADE_SCRIPT:-${HOME}/installation/mariadb/UpgradeMariaDB.sh}"
SEND_EMAIL="${SEND_EMAIL:-${HOME}/services/email/SendEmail.sh}"
LOCK_FILE="/run/lock/mariadb-auto-upgrade.lock"

die() { "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
	case "$1" in
		--driver) [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
		--branch) [ "$#" -ge 2 ] || die "Missing branch"; TARGET_BRANCH="$2"; shift 2 ;;
		--keep)   [ "$#" -ge 2 ] || die "Missing keep count"; KEEP_RELEASES="$2"; shift 2 ;;
		*)        die "Unknown argument: $1" ;;
	esac
done

case "${DRIVER}" in tarball|source) ;; *) die "Unsupported driver for AutoUpgradeMariaDB: ${DRIVER}" ;; esac
case "${KEEP_RELEASES}" in ""|*[!0-9]*|0) die "Invalid --keep value: ${KEEP_RELEASES} (must be >= 1)" ;; esac

[ "$("${ID:-id}" -u)" -eq 0 ] || die "Run as root."
[ -x "${MARIADB_BIN}" ] || die "Missing binary: ${MARIADB_BIN}"
[ -x "${UPGRADE_SCRIPT}" ] || die "Missing upgrade script: ${UPGRADE_SCRIPT}"
[ -L "${CURRENT_LINK}" ] || die "No ${CURRENT_LINK} symlink found"

"${MKDIR:-mkdir}" -p /run/lock
exec 9>"${LOCK_FILE}"
"${FLOCK:-flock}" -n 9 || exit 0

prune_old_releases() {
	[ -d "${RELEASES_DIR}" ] || return 0
	ACTIVE_TARGET="$(readlink -f "${CURRENT_LINK}")"

	IDX=0
	for REL in $("${LS:-ls}" -1dt "${RELEASES_DIR}/mariadb-"* 2>/dev/null || true); do
		[ -d "${REL}" ] || continue
		IDX=$(( IDX + 1 ))
		[ "${IDX}" -le "${KEEP_RELEASES}" ] && continue
		[ "${REL}" = "${ACTIVE_TARGET}" ] && continue
		"${PRINTF:-printf}" "Pruning old release: %s\n" "${REL}"
		"${RM:-rm}" -rf "${REL}"
	done
}

ACTIVE_DIR="$(readlink -f "${CURRENT_LINK}")"
CURRENT_VER="${ACTIVE_DIR##*/mariadb-}"
[ -n "${CURRENT_VER}" ] || die "Unable to detect current MariaDB version from ${ACTIVE_DIR}"

[ -n "${TARGET_BRANCH}" ] || TARGET_BRANCH="$("${PRINTF:-printf}" '%s' "${CURRENT_VER}" | "${AWK:-awk}" -F. '{print $1"."$2}')"

PROTO="https://"
SUB="downloads"
DOM="mariadb"
TLD="org"
API_URL="${PROTO}${SUB}.${DOM}.${TLD}/rest-api/mariadb/${TARGET_BRANCH}/"


JSON="$("${WGET:-wget}" -q -O - "${API_URL}")" || die "Failed to fetch ${API_URL}"
LATEST_VER="$("${PRINTF:-printf}" '%s' "${JSON}" \
	| "${GREP:-grep}" -oE '"release_id"[[:space:]]*:[[:space:]]*"[0-9]+\.[0-9]+\.[0-9]+"' \
	| "${SED:-sed}" -e 's/.*"//' -e 's/"$//' \

	| sort -V | "${TAIL:-tail}" -n 1 || true)"

[ -n "${LATEST_VER}" ] || die "Could not parse latest version for branch ${TARGET_BRANCH} from ${API_URL}"

if [ "${CURRENT_VER}" = "${LATEST_VER}" ]; then
	"${PRINTF:-printf}" "MariaDB is already at latest %s version (%s).\n" "${TARGET_BRANCH}" "${CURRENT_VER}"
	prune_old_releases
	exit 0
fi

"${PRINTF:-printf}" "Upgrading MariaDB (%s): %s -> %s\n" "${DRIVER}" "${CURRENT_VER}" "${LATEST_VER}"
if "${UPGRADE_SCRIPT}" --driver "${DRIVER}" --version "${LATEST_VER}"; then
	prune_old_releases
	[ -x "${SEND_EMAIL}" ] && "${SEND_EMAIL}" "MARIADB AUTO-UPGRADE SUCCEEDED" "MariaDB upgraded cleanly from ${CURRENT_VER} to ${LATEST_VER}" "INFO" || true
else
	[ -x "${SEND_EMAIL}" ] && "${SEND_EMAIL}" "MARIADB AUTO-UPGRADE FAILED" "MariaDB upgrade from ${CURRENT_VER} to ${LATEST_VER} failed and was rolled back" "ERROR" || true
	exit 1
fi
