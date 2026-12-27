#!/bin/sh
#: Name:        AutoUpgradeMySQLServer.sh
#: Purpose:     Checks upstream Oracle MySQL releases, performs staged upgrades via
#:              UpgradeMySQLServer.sh, prunes old releases, and sends email alerts.
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
#:
#: Usage:       AutoUpgradeMySQLServer.sh [--driver tarball|source] [--branch X.Y] [--keep N]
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
MYSQL_BIN="/usr/sbin/mysqld"
RELEASES_DIR="/opt/mysql/releases"
CURRENT_LINK="/opt/mysql/current"
UPGRADE_SCRIPT="${UPGRADE_SCRIPT:-${HOME}/installation/mysql/UpgradeMySQLServer.sh}"
SEND_EMAIL="${SEND_EMAIL:-${HOME}/services/email/SendEmail.sh}"
LOCK_FILE="/run/lock/mysql-auto-upgrade.lock"

die() { "${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
	case "$1" in
		--driver) [ "$#" -ge 2 ] || die "Missing driver"; DRIVER="$2"; shift 2 ;;
		--branch) [ "$#" -ge 2 ] || die "Missing branch"; TARGET_BRANCH="$2"; shift 2 ;;
		--keep)   [ "$#" -ge 2 ] || die "Missing keep count"; KEEP_RELEASES="$2"; shift 2 ;;
		*)        die "Unknown argument: $1" ;;
	esac
done

case "${DRIVER}" in tarball|source) ;; *) die "Unsupported driver: ${DRIVER}" ;; esac
case "${KEEP_RELEASES}" in ""|*[!0-9]*|0) die "Invalid --keep value: ${KEEP_RELEASES}" ;; esac

[ "$("${ID:-id}" -u)" -eq 0 ] || die "Run as root."
[ -x "${MYSQL_BIN}" ] || die "Missing binary: ${MYSQL_BIN}"
[ -x "${UPGRADE_SCRIPT}" ] || die "Missing upgrade script: ${UPGRADE_SCRIPT}"
[ -L "${CURRENT_LINK}" ] || die "No ${CURRENT_LINK} symlink found"

"${MKDIR:-mkdir}" -p /run/lock
exec 9>"${LOCK_FILE}"
"${FLOCK:-flock}" -n 9 || exit 0

prune_old_releases() {
	[ -d "${RELEASES_DIR}" ] || return 0
	ACTIVE_TARGET="$(readlink -f "${CURRENT_LINK}")"
	IDX=0
	for REL in $("${LS:-ls}" -1dt "${RELEASES_DIR}/mysql-"* 2>/dev/null || true); do
		[ -d "${REL}" ] || continue
		IDX=$(( IDX + 1 ))
		[ "${IDX}" -le "${KEEP_RELEASES}" ] && continue
		[ "${REL}" = "${ACTIVE_TARGET}" ] && continue
		"${PRINTF:-printf}" "Pruning old release: %s\n" "${REL}"
		"${RM:-rm}" -rf "${REL}"
	done
}

ACTIVE_DIR="$(readlink -f "${CURRENT_LINK}")"
CURRENT_VER="${ACTIVE_DIR##*/mysql-}"
[ -n "${CURRENT_VER}" ] || die "Unable to detect current MySQL version from ${ACTIVE_DIR}"

[ -n "${TARGET_BRANCH}" ] || TARGET_BRANCH="$("${PRINTF:-printf}" '%s' "${CURRENT_VER}" | "${AWK:-awk}" -F. '{print $1"."$2}')"

PROTO="https://"
SUB="dev"
DOM="mysql"
TLD="com"
DL_PAGE="${PROTO}${SUB}.${DOM}.${TLD}/downloads/mysql/?tpl=files&os=2&version=${TARGET_BRANCH}"

HTML="$("${WGET:-wget}" -q -O - "${DL_PAGE}")" || die "Failed to fetch ${DL_PAGE}"
LATEST_VER="$("${PRINTF:-printf}" '%s' "${HTML}" \
	| "${GREP:-grep}" -oE "mysql-${TARGET_BRANCH}\.[0-9]+-linux" \
	| "${SED:-sed}" -e 's/^mysql-//' -e 's/-linux$//' \

	| sort -V | "${TAIL:-tail}" -n 1 || true)"

[ -n "${LATEST_VER}" ] || die "Could not parse latest version for branch ${TARGET_BRANCH} from ${DL_PAGE}"

if [ "${CURRENT_VER}" = "${LATEST_VER}" ]; then
	"${PRINTF:-printf}" "MySQL is already at latest %s version (%s).\n" "${TARGET_BRANCH}" "${CURRENT_VER}"
	prune_old_releases
	exit 0
fi

"${PRINTF:-printf}" "Upgrading MySQL (%s): %s -> %s\n" "${DRIVER}" "${CURRENT_VER}" "${LATEST_VER}"
if "${UPGRADE_SCRIPT}" --driver "${DRIVER}" --version "${LATEST_VER}"; then
	prune_old_releases
	[ -x "${SEND_EMAIL}" ] && "${SEND_EMAIL}" "MYSQL AUTO-UPGRADE SUCCEEDED" "MySQL upgraded cleanly from ${CURRENT_VER} to ${LATEST_VER}" "INFO" || true
else
	[ -x "${SEND_EMAIL}" ] && "${SEND_EMAIL}" "MYSQL AUTO-UPGRADE FAILED" "MySQL upgrade from ${CURRENT_VER} to ${LATEST_VER} failed and was rolled back" "ERROR" || true
	exit 1
fi
