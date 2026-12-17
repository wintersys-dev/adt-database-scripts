#!/bin/sh
set -e

HOME="$("${CAT:-/bin/cat}" /home/homedir.dat 2>/dev/null || "${CAT:-/bin/cat}" /home/buildhome.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
[ -r "${HOME}/helpers/services/Environment.sh" ] && . "${HOME}/helpers/services/Environment.sh"

# Parse optional --machine-type <role> flag before nala arguments
MACHINE_TYPE="generic"
if [ "${1:-}" = "--machine-type" ]
then
	MACHINE_TYPE="$2"
	shift 2
fi

OS_CODENAME="$("${AWK:-/usr/bin/awk}" -F= '/^VERSION_CODENAME=/{print $2}' /etc/os-release)"
BUNDLE="${OS_CODENAME}-amd64-${MACHINE_TYPE}-debs.tar.gz"
TMP_DIR="${HOME}/runtime/tmp/nala-cache-$$"
DS_OPS="${HOME}/providerscripts/datastore"
[ -d "${DS_OPS}" ] || DS_OPS="${HOME}/services/datastore/operations"

trap '"${RM:-/bin/rm}" -rf "${TMP_DIR}" /etc/apt/apt.conf.d/99-keep-debs' EXIT
"${MKDIR:-/bin/mkdir}" -p "${TMP_DIR}"
"${PRINTF:-/usr/bin/printf}" 'APT::Keep-Downloaded-Packages "true";\n' > /etc/apt/apt.conf.d/99-keep-debs

# 1. Try restoring cached .deb files and apt lists from S3
"${DS_OPS}/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true
if "${DS_OPS}/GetFromDatastore.sh" "software-cache" "${BUNDLE}" "${TMP_DIR}" >/dev/null 2>&1 && [ -f "${TMP_DIR}/${BUNDLE}" ]
then
	"${ECHO:-/bin/echo}" "Restoring packages from S3 cache (${BUNDLE})..."
	"${TAR:-/bin/tar}" -xzf "${TMP_DIR}/${BUNDLE}" -C / --no-same-owner
else
	"${ECHO:-/bin/echo}" "Cache miss (${BUNDLE}). Updating from main repositories..."
	DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update </dev/null
fi

# 2. Count existing .deb files, run nala (via eatmydata if available), and upload to S3 if new .deb files were downloaded
BEFORE="$("${FIND:-/usr/bin/find}" /var/cache/apt/archives -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l)"
if [ -x "${EAT_MY_DATA:-/usr/bin/eatmydata}" ]
then
	DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA:-/usr/bin/eatmydata}" "${NALA:-/usr/bin/nala}" "$@" </dev/null
else
	DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" "$@" </dev/null
fi
AFTER="$("${FIND:-/usr/bin/find}" /var/cache/apt/archives -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l)"

if [ "${1:-}" = "install" ] && [ "${AFTER}" -gt "${BEFORE}" ]
then
	"${ECHO:-/bin/echo}" "Uploading updated cache bundle (${BUNDLE}) to S3..."
	"${RM:-/bin/rm}" -rf /var/lib/apt/lists/partial /var/lib/apt/lists/lock
	"${TAR:-/bin/tar}" -czf "${TMP_DIR}/${BUNDLE}" -C / var/cache/apt/archives var/lib/apt/lists
	"${DS_OPS}/PutToDatastore.sh" "software-cache" "${TMP_DIR}/${BUNDLE}" root distributed yes
fi
