#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit wrapper for Nala with machine-specific S3 .deb read-through caching and atomic process locking.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.3
#:
#: Usage:       nala_wrapper.sh [--machine-type <type>] [--refresh-cache] [--cache-ttl <days>] <nala-args...>
#:              nala_wrapper.sh [-h|--help]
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
####################################################################################
set -e

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-/bin/grep}" '^#:' "$0" | "${CUT:-/usr/bin/cut}" -c 4-
	exit 0
fi

if [ -r /home/homedir.dat ]
then
	HOME="$("${CAT:-/bin/cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ -z "${HOME:-}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO:-/bin/echo}" "ERROR: Invalid HOME." >&2
	exit 1
fi

REFRESH_CACHE="${REFRESH_PKG_CACHE:-0}"
CACHE_TTL_DAYS="${PKG_CACHE_TTL_DAYS:-7}"
MACHINE_TYPE="${PKG_MACHINE_TYPE:-}"
APT_ARCHIVES="/var/cache/apt/archives"
APT_LISTS="/var/lib/apt/lists"
TMP_CACHE="${HOME}/runtime/tmp/nala-cache-$$"
APT_CONFIG="/etc/apt/apt.conf.d/99-keep-debs-$$"
LOCK_FILE="/run/lock/nala-wrapper.lock"

# Parse wrapper flags
while [ $# -gt 0 ]
do
	case "$1" in
		--machine-type)
			MACHINE_TYPE="$2"
			shift 2
			;;
		--refresh-cache)
			REFRESH_CACHE=1
			shift
			;;
		--cache-ttl)
			CACHE_TTL_DAYS="$2"
			shift 2
			;;
		*)
			break
			;;
	esac
done

cleanup()
{
	"${RM:-/bin/rm}" -f "${APT_CONFIG}"
	"${RM:-/bin/rm}" -rf "${TMP_CACHE}"
}
trap cleanup EXIT HUP INT TERM

"${MKDIR:-/bin/mkdir}" -p /run/lock "${HOME}/runtime/tmp" "${TMP_CACHE}"

# Atomic process lock (automatically released even on kill -9)
exec 9>"${LOCK_FILE}"
"${FLOCK:-/usr/bin/flock}" -x 9
DS_OPS="${HOME}/services/datastore/operations"
[ -d "${DS_OPS}" ] || DS_OPS="${HOME}/providerscripts/datastore"

IS_INSTALL=0
BUNDLE_RESTORED=0

if [ "${1:-}" = "install" ]
then
	"${ECHO:-/bin/echo}" "Preparing to install packages: $*"

	# Purge conflicting firewall persistence packages if installing ufw
	for arg in "$@"
	do
		case "${arg}" in
			ufw|ufw=*)
				if "${DPKG:-/usr/bin/dpkg}" -s netfilter-persistent >/dev/null 2>&1 || "${DPKG:-/usr/bin/dpkg}" -s iptables-persistent >/dev/null 2>&1
				then
					"${ECHO:-/bin/echo}" "Removing conflicting netfilter-persistent packages before installing ufw..."
					DEBIAN_FRONTEND=noninteractive "${APT_GET:-/usr/bin/apt-get}" purge -y netfilter-persistent iptables-persistent >/dev/null 2>&1 || true
				fi
				break
				;;
		esac
	done

	if [ -x "${DS_OPS}/MountDatastore.sh" ]
	then
		IS_INSTALL=1
		OS_CODENAME="$("${AWK:-/usr/bin/awk}" -F= '/^VERSION_CODENAME=/{print $2}' /etc/os-release 2>/dev/null || "${ECHO:-/bin/echo}" linux)"
		OS_ARCH="$("${DPKG:-/usr/bin/dpkg}" --print-architecture 2>/dev/null || "${ECHO:-/bin/echo}" amd64)"

		# Auto-detect machine type if not explicitly passed via --machine-type or PKG_MACHINE_TYPE
		if [ -z "${MACHINE_TYPE}" ]
		then
			if [ -f /home/buildhome.dat ]
			then
				MACHINE_TYPE="buildmachine"
			elif [ -r "${HOME}/runtime/MACHINE_TYPE" ]
			then
				MACHINE_TYPE="$("${CAT:-/bin/cat}" "${HOME}/runtime/MACHINE_TYPE")"
			else
				MACHINE_TYPE="$("${HOSTNAME:-/bin/hostname}" -s | "${SED:-/bin/sed}" -E 's/-[0-9]+$//; s/[^a-zA-Z0-9_-]//g')"
			fi
		fi
		[ -z "${MACHINE_TYPE}" ] && MACHINE_TYPE="generic"

		BUNDLE_FILE="${OS_CODENAME}-${OS_ARCH}-${MACHINE_TYPE}-debs.tar.gz"

		"${PRINTF:-/usr/bin/printf}" 'APT::Keep-Downloaded-Packages "true";\n' > "${APT_CONFIG}"
		"${ECHO:-/bin/echo}" "man-db man-db/auto-update boolean false" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}" 2>/dev/null || true

		"${DS_OPS}/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true

		if [ "${REFRESH_CACHE}" -eq 1 ]
		then
			"${ECHO:-/bin/echo}" "Cache refresh requested (--refresh-cache). Bypassing S3 cache and fetching from main repositories..."
		elif "${DS_OPS}/GetFromDatastore.sh" "software-cache" "${BUNDLE_FILE}" "${TMP_CACHE}" >/dev/null 2>&1 && \
			[ -f "${TMP_CACHE}/${BUNDLE_FILE}" ]
		then
			"${TAR:-/bin/tar}" -xzf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}" --no-same-owner 2>/dev/null || true
			CREATED_EPOCH="$("${CAT:-/bin/cat}" "${TMP_CACHE}/created_at" 2>/dev/null || "${ECHO:-/bin/echo}" 0)"
			NOW_EPOCH="$("${DATE:-/bin/date}" +%s)"
			AGE_DAYS=$(( (NOW_EPOCH - CREATED_EPOCH) / 86400 ))

			if [ "${CREATED_EPOCH}" -gt 0 ] && [ $((NOW_EPOCH - CREATED_EPOCH)) -le $((CACHE_TTL_DAYS * 86400)) ]
			then
				"${CP:-/bin/cp}" -n "${TMP_CACHE}/archives/"*.deb "${APT_ARCHIVES}/" 2>/dev/null || true
				"${FIND:-/usr/bin/find}" "${APT_LISTS}" -maxdepth 1 -type f -delete 2>/dev/null || true
				"${CP:-/bin/cp}" -rf "${TMP_CACHE}/lists/"* "${APT_LISTS}/" 2>/dev/null || true
				RESTORED_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
				BUNDLE_RESTORED=1
				"${ECHO:-/bin/echo}" "S3 cache HIT (${BUNDLE_FILE}, age: ${AGE_DAYS}d/${CACHE_TTL_DAYS}d). Staged ${RESTORED_COUNT} cached .deb files."
			else
				"${ECHO:-/bin/echo}" "S3 cache EXPIRED (${BUNDLE_FILE}, age: ${AGE_DAYS}d > ${CACHE_TTL_DAYS}d). Fetching fresh packages from main repositories..."
			fi
		else
			"${ECHO:-/bin/echo}" "S3 cache MISS (${BUNDLE_FILE}). Fetching packages from main repositories..."
		fi

		if [ "${BUNDLE_RESTORED}" -eq 0 ]
		then
			"${ECHO:-/bin/echo}" "Updating package lists from main repositories..."
			DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null
		fi
	fi
fi
BEFORE_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
RETRY=0
MAX_RETRIES=5

while [ "${RETRY}" -lt "${MAX_RETRIES}" ]
do
	RETRY=$((RETRY + 1))
	STATUS=0

	"${ECHO:-/bin/echo}" "Executing nala (attempt ${RETRY}/${MAX_RETRIES})..."
	if [ -x "${EATMYDATA:-/usr/bin/eatmydata}" ]
	then
		DEBIAN_FRONTEND=noninteractive "${EATMYDATA:-/usr/bin/eatmydata}" "${NALA:-/usr/bin/nala}" "$@" < /dev/null || STATUS=$?
	else
		DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" "$@" < /dev/null || STATUS=$?
	fi

	if [ "${STATUS}" -eq 0 ]
	then
		AFTER_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
		NEW_DOWNLOADS=$((AFTER_COUNT - BEFORE_COUNT))

		if [ "${IS_INSTALL}" -eq 1 ]
		then
			if [ "${BUNDLE_RESTORED}" -eq 1 ] && [ "${NEW_DOWNLOADS}" -eq 0 ]
			then
				"${ECHO:-/bin/echo}" "Installed packages from S3 cache (${BEFORE_COUNT} cached .deb files available, 0 downloaded from main repositories)."
			elif [ "${BUNDLE_RESTORED}" -eq 1 ] && [ "${NEW_DOWNLOADS}" -gt 0 ]
			then
				"${ECHO:-/bin/echo}" "Installed packages using hybrid S3 cache + main repositories (${BEFORE_COUNT} cached, ${NEW_DOWNLOADS} newly downloaded from main repositories)."
			else
				"${ECHO:-/bin/echo}" "Installed packages from main repositories (${NEW_DOWNLOADS} .deb files downloaded)."
			fi
		fi

		if [ "${IS_INSTALL}" -eq 1 ] && [ "${AFTER_COUNT}" -gt 0 ] && \
			{ [ "${BUNDLE_RESTORED}" -eq 0 ] || [ "${AFTER_COUNT}" -gt "${BEFORE_COUNT}" ]; }
		then
			"${ECHO:-/bin/echo}" "Packaging ${AFTER_COUNT} .deb files and apt lists into ${BUNDLE_FILE} for S3 software-cache..."
			"${MKDIR:-/bin/mkdir}" -p "${TMP_CACHE}/upload/archives" "${TMP_CACHE}/upload/lists"
			"${DATE:-/bin/date}" +%s > "${TMP_CACHE}/upload/created_at"
			"${CP:-/bin/cp}" -f "${APT_ARCHIVES}/"*.deb "${TMP_CACHE}/upload/archives/" 2>/dev/null || true
			"${CP:-/bin/cp}" -rf "${APT_LISTS}/"* "${TMP_CACHE}/upload/lists/" 2>/dev/null || true
			"${RM:-/bin/rm}" -rf "${TMP_CACHE}/upload/lists/partial" "${TMP_CACHE}/upload/lists/lock"

			"${TAR:-/bin/tar}" -czf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}/upload" created_at archives lists
			if "${DS_OPS}/PutToDatastore.sh" "software-cache" "${TMP_CACHE}/${BUNDLE_FILE}" root distributed yes
			then
				"${ECHO:-/bin/echo}" "Successfully uploaded ${BUNDLE_FILE} to S3 software-cache."
			else
				"${ECHO:-/bin/echo}" "Warning: Cache upload failed for ${BUNDLE_FILE}."
			fi
		fi

		"${ECHO:-/bin/echo}" "Nala command completed successfully."
		exit 0
	fi

	"${ECHO:-/bin/echo}" "Warning: Nala failed (attempt ${RETRY}/${MAX_RETRIES}, exit code: ${STATUS}). Repairing and retrying..."
	if [ "${IS_INSTALL}" -eq 1 ] && [ "${BUNDLE_RESTORED}" -eq 1 ]
	then
		"${ECHO:-/bin/echo}" "Restored cache may be stale. Refreshing package lists from main repositories..."
		BUNDLE_RESTORED=0
		DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null || true
	fi

	"${DPKG:-/usr/bin/dpkg}" --configure -a >/dev/null 2>&1 || true
	if [ "${RETRY}" -lt "${MAX_RETRIES}" ]
	then
		"${SLEEP:-/bin/sleep}" 5
	fi
done

"${ECHO:-/bin/echo}" "Error: Nala failed after ${MAX_RETRIES} attempts."
exit "${STATUS}"

