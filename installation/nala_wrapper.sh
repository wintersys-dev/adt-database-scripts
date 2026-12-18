#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit wrapper for Nala with pluggable machine-specific .deb read-through caching and atomic process locking.
#: Author:      Peter Winter
#: Date:        18/12/2026
#: Version:     2.0
#:
#: Usage:       nala_wrapper.sh [--cache-driver <driver>] [--machine-type <type>] [--refresh-cache] [--bypass-cache] [--cache-ttl <days>] <nala-args...>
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
	IFS= read -r HOME < /home/homedir.dat || true
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]
then
	IFS= read -r HOME < /home/buildhome.dat || true
	[ -r "${HOME}/helpers/services/Environment.sh" ] && . "${HOME}/helpers/services/Environment.sh"
fi

if [ -z "${HOME:-}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO:-/bin/echo}" "ERROR: Invalid HOME." >&2
	exit 1
fi

CACHE_DRIVER="s3"
REFRESH_CACHE="${REFRESH_PKG_CACHE:-0}"
BYPASS_CACHE="${BYPASS_PKG_CACHE:-0}"
CACHE_TTL_DAYS="${PKG_CACHE_TTL_DAYS:-7}"
MACHINE_TYPE="${PKG_MACHINE_TYPE:-}"
APT_ARCHIVES="/var/cache/apt/archives"
APT_LISTS="/var/lib/apt/lists"
TMP_CACHE="${HOME}/runtime/tmp/nala-cache-$$"
APT_CONFIG="/etc/apt/apt.conf.d/99-keep-debs-$$"
HYDRATED_FLAG="${HOME}/runtime/CACHE_HYDRATED"
CREATED_AT_FILE="${HOME}/runtime/CACHE_CREATED_AT"
POLICY_RC="/usr/sbin/policy-rc.d"
POLICY_RC_CREATED=0
LOCK_FILE="/run/lock/nala-wrapper.lock"

# Parse wrapper flags regardless of position
ARG_COUNT=$#
I=0
while [ "${I}" -lt "${ARG_COUNT}" ]
do
	ARG="$1"
	shift
	I=$((I + 1))

	case "${ARG}" in
		--cache-driver)
			CACHE_DRIVER="$1"
			shift
			I=$((I + 1))
			;;
		--machine-type)
			MACHINE_TYPE="$1"
			shift
			I=$((I + 1))
			;;
		--refresh-cache)
			REFRESH_CACHE=1
			;;
		--bypass-cache)
			BYPASS_CACHE=1
			;;
		--cache-ttl)
			CACHE_TTL_DAYS="$1"
			shift
			I=$((I + 1))
			;;
		*)
			set -- "$@" "${ARG}"
			;;
	esac
done

cleanup()
{
	[ "${POLICY_RC_CREATED}" -eq 1 ] && "${RM:-/bin/rm}" -f "${POLICY_RC}"
	"${RM:-/bin/rm}" -f "${APT_CONFIG}"
	"${RM:-/bin/rm}" -rf "${TMP_CACHE}"
}
trap cleanup EXIT HUP INT TERM

"${MKDIR:-/bin/mkdir}" -p /run/lock "${HOME}/runtime/tmp" "${TMP_CACHE}"

exec 9>"${LOCK_FILE}"
"${FLOCK:-/usr/bin/flock}" -x 9
DRIVER_DIR="${HOME}/installation/cache_drivers/${CACHE_DRIVER}"
IS_INSTALL=0
BUNDLE_RESTORED=0
ALREADY_HYDRATED=0

if [ "${1:-}" = "install" ]
then
	if [ "${BYPASS_CACHE}" -eq 1 ]
	then
		"${ECHO:-/bin/echo}" "Cache bypassed (--bypass-cache). Installing directly from main repositories: $*"
		DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null
	elif [ "${CACHE_DRIVER}" != "none" ] && [ -x "${DRIVER_DIR}/InitCache.sh" ] && [ -x "${DRIVER_DIR}/GetCacheBundle.sh" ]
	then
		"${ECHO:-/bin/echo}" "Preparing to install packages (driver: ${CACHE_DRIVER}): $*"
		IS_INSTALL=1
		OS_CODENAME="$("${AWK:-/usr/bin/awk}" -F= '/^VERSION_CODENAME=/{print $2}' /etc/os-release 2>/dev/null || "${ECHO:-/bin/echo}" linux)"
		OS_ARCH="$("${DPKG:-/usr/bin/dpkg}" --print-architecture 2>/dev/null || "${ECHO:-/bin/echo}" amd64)"

		if [ -n "${MACHINE_TYPE}" ]
		then
			"${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
			"${PRINTF:-/usr/bin/printf}" "%s\n" "${MACHINE_TYPE}" > "${HOME}/runtime/MACHINE_TYPE"
		elif [ -r "${HOME}/runtime/MACHINE_TYPE" ]
		then
			MACHINE_TYPE="$("${CAT:-/bin/cat}" "${HOME}/runtime/MACHINE_TYPE")"
		elif [ ! -f /home/homedir.dat ] && [ -f /home/buildhome.dat ]
		then
			MACHINE_TYPE="database"
		else
			MACHINE_TYPE="$("${HOSTNAME:-/bin/hostname}" -s | "${AWK:-/usr/bin/awk}" -F'-' '{print $1}' | "${SED:-/bin/sed}" 's/[^a-zA-Z0-9_-]//g')"
		fi
		[ -z "${MACHINE_TYPE}" ] && MACHINE_TYPE="generic"

		BUNDLE_FILE="${OS_CODENAME}-${OS_ARCH}-${MACHINE_TYPE}-debs.tar.gz"

		"${PRINTF:-/bin/printf}" 'APT::Keep-Downloaded-Packages "true";\n' > "${APT_CONFIG}"
		"${DRIVER_DIR}/InitCache.sh" || true

		if [ "${REFRESH_CACHE}" -eq 1 ]
		then
			"${RM:-/bin/rm}" -f "${HYDRATED_FLAG}" "${CREATED_AT_FILE}"
			"${ECHO:-/bin/echo}" "Cache refresh requested (--refresh-cache). Bypassing ${CACHE_DRIVER} cache and fetching from main repositories..."
		elif [ -f "${HYDRATED_FLAG}" ]
		then
			ALREADY_HYDRATED=1
			"${ECHO:-/bin/echo}" "Cache already hydrated on this machine (${HYDRATED_FLAG}). Skipping duplicate ${BUNDLE_FILE} download."
		elif "${DRIVER_DIR}/GetCacheBundle.sh" "${BUNDLE_FILE}" "${TMP_CACHE}" && [ -f "${TMP_CACHE}/${BUNDLE_FILE}" ]
		then
			"${TAR:-/bin/tar}" -xzf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}" --no-same-owner 2>/dev/null || true
			CREATED_EPOCH="$("${CAT:-/bin/cat}" "${TMP_CACHE}/created_at" 2>/dev/null || "${ECHO:-/bin/echo}" 0)"
			NOW_EPOCH="$("${DATE:-/bin/date}" +%s)"
			AGE_DAYS=$(( (NOW_EPOCH - CREATED_EPOCH) / 86400 ))

			if [ "${CREATED_EPOCH}" -gt 0 ] && [ $((NOW_EPOCH - CREATED_EPOCH)) -le $((CACHE_TTL_DAYS * 86400)) ]
			then
				"${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
				"${PRINTF:-/bin/printf}" "%s\n" "${CREATED_EPOCH}" > "${CREATED_AT_FILE}"
				"${MV:-/bin/mv}" -f "${TMP_CACHE}/archives/"*.deb "${APT_ARCHIVES}/" 2>/dev/null || true
				"${FIND:-/usr/bin/find}" "${APT_LISTS}" -maxdepth 1 -type f -delete 2>/dev/null || true
				"${MV:-/bin/mv}" -f "${TMP_CACHE}/lists/"* "${APT_LISTS}/" 2>/dev/null || true

				RESTORED_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
				BUNDLE_RESTORED=1
				"${ECHO:-/bin/echo}" "Cache HIT [${CACHE_DRIVER}] (${BUNDLE_FILE}, age: ${AGE_DAYS}d/${CACHE_TTL_DAYS}d). Staged ${RESTORED_COUNT} cached .deb files."
			else
				"${ECHO:-/bin/echo}" "Cache EXPIRED [${CACHE_DRIVER}] (${BUNDLE_FILE}, age: ${AGE_DAYS}d > ${CACHE_TTL_DAYS}d). Fetching fresh packages from main repositories..."
			fi
		else
			"${ECHO:-/bin/echo}" "Cache MISS [${CACHE_DRIVER}] (${BUNDLE_FILE}). Fetching packages from main repositories..."
		fi

		if [ "${BUNDLE_RESTORED}" -eq 0 ] && [ "${ALREADY_HYDRATED}" -eq 0 ]
		then
			"${ECHO:-/bin/echo}" "Updating package lists from main repositories..."
			DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null
		fi
	else
		"${ECHO:-/bin/echo}" "Caching disabled or driver '${CACHE_DRIVER}' not found. Installing directly from main repositories..."
		DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null
	fi
fi

BEFORE_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
RETRY=0
MAX_RETRIES=5

if [ "${IS_INSTALL}" -eq 1 ] && [ ! -e "${POLICY_RC}" ]
then
	"${PRINTF:-/bin/printf}" '#!/bin/sh\nexit 101\n' > "${POLICY_RC}"
	"${CHMOD:-/bin/chmod}" 755 "${POLICY_RC}"
	POLICY_RC_CREATED=1
fi

export INITRD=No
"${ECHO:-/bin/echo}" "man-db man-db/auto-update boolean false" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}" 2>/dev/null || true

while [ "${RETRY}" -lt "${MAX_RETRIES}" ]
do
	RETRY=$((RETRY + 1))
	STATUS=0

	"${ECHO:-/bin/echo}" "Executing nala (attempt ${RETRY}/${MAX_RETRIES})..."
	if [ "${IS_INSTALL}" -eq 1 ] && [ "${BUNDLE_RESTORED}" -eq 1 ]
	then
		# Never let cached ufw*.deb overwrite netfilter-persistent/iptables-persistent
		if "${DPKG:-/usr/bin/dpkg}" -s netfilter-persistent >/dev/null 2>&1 || \
		   "${DPKG:-/usr/bin/dpkg}" -s iptables-persistent >/dev/null 2>&1 || \
		   case " $* " in *" netfilter-persistent "*|*" iptables-persistent "*) true ;; *) false ;; esac
		then
			"${RM:-/bin/rm}" -f "${APT_ARCHIVES}"/ufw_*.deb
		fi

		RESTORED_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
		"${ECHO:-/bin/echo}" "Fast-path installing ${RESTORED_COUNT} cached .deb files directly via dpkg..."

		if [ -x "${EAT_MY_DATA:-/usr/bin/eatmydata}" ]
		then
			DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA:-/usr/bin/eatmydata}" "${DPKG:-/usr/bin/dpkg}" -i --force-confdef --force-confold "${APT_ARCHIVES}/"*.deb </dev/null || STATUS=$?
		else
			DEBIAN_FRONTEND=noninteractive "${DPKG:-/usr/bin/dpkg}" -i --force-confdef --force-confold "${APT_ARCHIVES}/"*.deb </dev/null || STATUS=$?
		fi

		if [ "${STATUS}" -ne 0 ]
		then
			"${ECHO:-/bin/echo}" "Direct dpkg pass reported missing dependencies; falling back to nala..."
			STATUS=0
			if [ -x "${EAT_MY_DATA:-/usr/bin/eatmydata}" ]
			then
				DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA:-/usr/bin/eatmydata}" "${NALA:-/usr/bin/nala}" "$@" </dev/null || STATUS=$?
			else
				DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" "$@" </dev/null || STATUS=$?
			fi
		fi
	elif [ -x "${EAT_MY_DATA:-/usr/bin/eatmydata}" ]
	then
		DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA:-/usr/bin/eatmydata}" "${NALA:-/usr/bin/nala}" "$@" </dev/null || STATUS=$?
	else
		DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" "$@" </dev/null || STATUS=$?
	fi
	if [ "${STATUS}" -eq 0 ]
	then
		if [ "${POLICY_RC_CREATED}" -eq 1 ]
		then
			"${RM:-/bin/rm}" -f "${POLICY_RC}"
			POLICY_RC_CREATED=0
		fi

		AFTER_COUNT="$("${FIND:-/usr/bin/find}" "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
		NEW_DOWNLOADS=$((AFTER_COUNT - BEFORE_COUNT))

		if [ "${IS_INSTALL}" -eq 1 ]
		then
			"${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
			"${TOUCH:-/bin/touch}" "${HYDRATED_FLAG}"

			if { [ "${BUNDLE_RESTORED}" -eq 1 ] || [ "${ALREADY_HYDRATED}" -eq 1 ]; } && [ "${NEW_DOWNLOADS}" -eq 0 ]
			then
				"${ECHO:-/bin/echo}" "Installed packages from ${CACHE_DRIVER} cache (${BEFORE_COUNT} cached .deb files available, 0 downloaded from main repositories)."
			elif { [ "${BUNDLE_RESTORED}" -eq 1 ] || [ "${ALREADY_HYDRATED}" -eq 1 ]; } && [ "${NEW_DOWNLOADS}" -gt 0 ]
			then
				"${ECHO:-/bin/echo}" "Installed packages using hybrid ${CACHE_DRIVER} cache + main repositories (${BEFORE_COUNT} cached, ${NEW_DOWNLOADS} newly downloaded from main repositories)."
			else
				"${ECHO:-/bin/echo}" "Installed packages from main repositories (${NEW_DOWNLOADS} .deb files downloaded)."
			fi
		fi

		if [ "${IS_INSTALL}" -eq 1 ] && [ "${AFTER_COUNT}" -gt 0 ] && [ -x "${DRIVER_DIR}/PutCacheBundle.sh" ] && \
			{ { [ "${BUNDLE_RESTORED}" -eq 0 ] && [ "${ALREADY_HYDRATED}" -eq 0 ]; } || [ "${AFTER_COUNT}" -gt "${BEFORE_COUNT}" ]; }
		then
			"${MKDIR:-/bin/mkdir}" -p "${TMP_CACHE}/upload/archives" "${TMP_CACHE}/upload/lists"

			if [ -r "${CREATED_AT_FILE}" ] && { [ "${BUNDLE_RESTORED}" -eq 1 ] || [ "${ALREADY_HYDRATED}" -eq 1 ]; }
			then
				"${CAT:-/bin/cat}" "${CREATED_AT_FILE}" > "${TMP_CACHE}/upload/created_at"
			else
				NOW_EPOCH="$("${DATE:-/bin/date}" +%s)"
				"${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
				"${PRINTF:-/bin/printf}" "%s\n" "${NOW_EPOCH}" > "${CREATED_AT_FILE}"
				"${PRINTF:-/bin/printf}" "%s\n" "${NOW_EPOCH}" > "${TMP_CACHE}/upload/created_at"
			fi

			"${CP:-/bin/cp}" -f "${APT_ARCHIVES}/"*.deb "${TMP_CACHE}/upload/archives/" 2>/dev/null || true
			"${CP:-/bin/cp}" -rf "${APT_LISTS}/"* "${TMP_CACHE}/upload/lists/" 2>/dev/null || true
			"${RM:-/bin/rm}" -rf "${TMP_CACHE}/upload/lists/partial" "${TMP_CACHE}/upload/lists/lock"

			TOTAL_PACKAGED="$("${FIND:-/bin/find}" "${TMP_CACHE}/upload/archives" -maxdepth 1 -name '*.deb' | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
			"${ECHO:-/bin/echo}" "Packaging ${TOTAL_PACKAGED} .deb files and apt lists into ${BUNDLE_FILE} for ${CACHE_DRIVER} cache..."
			if command -v pigz >/dev/null 2>&1
			then
				"${TAR:-/bin/tar}" -cf - -C "${TMP_CACHE}/upload" created_at archives lists | pigz > "${TMP_CACHE}/${BUNDLE_FILE}"
			else
				"${TAR:-/bin/tar}" -czf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}/upload" created_at archives lists
			fi

			if "${DRIVER_DIR}/PutCacheBundle.sh" "${TMP_CACHE}/${BUNDLE_FILE}"
			then
				"${ECHO:-/bin/echo}" "Successfully stored ${BUNDLE_FILE} via ${CACHE_DRIVER} cache driver."
			else
				"${ECHO:-/bin/echo}" "Warning: Cache store failed for ${BUNDLE_FILE} via ${CACHE_DRIVER} driver."
			fi
		fi

		"${ECHO:-/bin/echo}" "Nala command completed successfully."
		exit 0
	fi

	"${ECHO:-/bin/echo}" "Warning: Nala failed (attempt ${RETRY}/${MAX_RETRIES}, exit code: ${STATUS}). Repairing and retrying..."
	if [ "${IS_INSTALL}" -eq 1 ] && { [ "${BUNDLE_RESTORED}" -eq 1 ] || [ "${ALREADY_HYDRATED}" -eq 1 ]; }
	then
		"${ECHO:-/bin/echo}" "Restored cache may be stale. Refreshing package lists from main repositories..."
		BUNDLE_RESTORED=0
		ALREADY_HYDRATED=0
		"${RM:-/bin/rm}" -f "${HYDRATED_FLAG}" "${CREATED_AT_FILE}"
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
