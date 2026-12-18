#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit lightweight wrapper for Nala with atomic process locking, non-interactive safeguards, and automatic retries.
#: Author:      Peter Winter
#: Date:        18/12/2026
#: Version:     1.0
#:
#: Usage:       nala_wrapper.sh <nala-args...>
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

POLICY_RC="/usr/sbin/policy-rc.d"
POLICY_RC_CREATED=0
LOCK_FILE="/run/lock/nala-wrapper.lock"

# Strip legacy cache flags if still passed by existing provisioning scripts
ARG_COUNT=$#
I=0
while [ "${I}" -lt "${ARG_COUNT}" ]
do
	ARG="$1"
	shift
	I=$((I + 1))

	case "${ARG}" in
		--cache-type|--machine-type|--cache-ttl)
			shift
			I=$((I + 1))
			;;
		--refresh-cache|--bypass-cache)
			;;
		*)
			set -- "$@" "${ARG}"
			;;
	esac
done

cleanup()
{
	[ "${POLICY_RC_CREATED}" -eq 1 ] && "${RM:-/bin/rm}" -f "${POLICY_RC}"
}
trap cleanup EXIT HUP INT TERM

"${MKDIR:-/bin/mkdir}" -p /run/lock

exec 9>"${LOCK_FILE}"
"${FLOCK:-/usr/bin/flock}" -x 9

IS_INSTALL=0
if [ "${1:-}" = "install" ]
then
	IS_INSTALL=1
	"${ECHO:-/bin/echo}" "Updating package lists..."
	DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" update < /dev/null
fi

if [ "${IS_INSTALL}" -eq 1 ] && [ ! -e "${POLICY_RC}" ]
then
	"${PRINTF:-/bin/printf}" '#!/bin/sh\nexit 101\n' > "${POLICY_RC}"
	"${CHMOD:-/bin/chmod}" 755 "${POLICY_RC}"
	POLICY_RC_CREATED=1
fi

export INITRD=No
"${ECHO:-/bin/echo}" "man-db man-db/auto-update boolean false" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}" 2>/dev/null || true

RETRY=0
MAX_RETRIES=5

while [ "${RETRY}" -lt "${MAX_RETRIES}" ]
do
	RETRY=$((RETRY + 1))
	STATUS=0

	"${ECHO:-/bin/echo}" "Executing nala (attempt ${RETRY}/${MAX_RETRIES}): $*"
	if [ -x "${EAT_MY_DATA:-/usr/bin/eatmydata}" ]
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

		"${ECHO:-/bin/echo}" "Nala command completed successfully."
		exit 0
	fi

	"${ECHO:-/bin/echo}" "Warning: Nala failed (attempt ${RETRY}/${MAX_RETRIES}, exit code: ${STATUS}). Repairing and retrying..."
	"${DPKG:-/usr/bin/dpkg}" --configure -a >/dev/null 2>&1 || true

	if [ "${RETRY}" -lt "${MAX_RETRIES}" ]
	then
		"${SLEEP:-/bin/sleep}" 5
	fi
done

"${ECHO:-/bin/echo}" "Error: Nala failed after ${MAX_RETRIES} attempts."
exit "${STATUS}"
