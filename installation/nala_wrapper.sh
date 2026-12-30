#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Fast, resilient, idempotent wrapper for Nala / apt-get with
#:              unattended-upgrades and dpkg lock protection in The Wintersys
#:              Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        30/12/2026
#: Version:     1.2
#:
#: Usage:       ${HOME}/installation/nala_wrapper.sh <nala-args...>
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

if [ -r /home/homedir.dat ]
then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	if [ -r "${HOME}/utilities/config/Environment.sh" ]
	then
		. "${HOME}/utilities/config/Environment.sh"
	fi
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
FLOCK="${FLOCK:-$(command -v flock 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/flock')}"
DPKG="${DPKG:-$(command -v dpkg 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/dpkg')}"
SLEEP="${SLEEP:-$(command -v sleep 2>/dev/null || "${PRINTF:-printf}" '/bin/sleep')}"
EATMYDATA="${EATMYDATA:-$(command -v eatmydata 2>/dev/null || true)}"
DEBCONF_SET_SELECTIONS="${DEBCONF_SET_SELECTIONS:-$(command -v debconf-set-selections 2>/dev/null || true)}"

LOCK_FILE="/run/lock/nala-wrapper.lock"
MAX_RETRIES=5
RETRY_DELAY=5
EXTERNAL_LOCK_TIMEOUT=180

die() {
	"${PRINTF:-printf}" "ERROR: %s\n" "$*" >&2
	exit 1
}

if [ "$#" -eq 0 ]
then
	"${PRINTF:-printf}" "Usage: %s <nala-args...>\n" "$0" >&2
	exit 1
fi

[ "$("${ID:-id}" -u)" -eq 0 ] || die "nala_wrapper.sh must be run as root."
command -v "${FLOCK}" >/dev/null 2>&1 || die "Missing dependency: ${FLOCK}"
command -v "${DPKG}" >/dev/null 2>&1 || die "Missing dependency: ${DPKG}"

# Select nala if available, otherwise fall back to apt-get
if command -v "${NALA:-nala}" >/dev/null 2>&1
then
	PKG_MGR="${NALA:-nala}"
elif command -v "${APT_GET:-apt-get}" >/dev/null 2>&1
then
	PKG_MGR="${APT_GET:-apt-get}"
else
	die "Neither nala nor apt-get is available."
fi

# Helper to run commands with eatmydata when available to avoid slow fsync() calls
run_with_eatmydata() {
	if [ -n "${EATMYDATA}" ] && command -v "${EATMYDATA}" >/dev/null 2>&1
	then
		"${EATMYDATA}" "$@"
	else
		"$@"
	fi
}

# 1. Acquire atomic wrapper lock
"${MKDIR:-mkdir}" -p /run/lock
exec 9>"${LOCK_FILE}"
if ! "${FLOCK}" -n 9
then
	"${PRINTF:-printf}" "Waiting for another wrapper instance to complete...\n"
	"${FLOCK}" -x 9
fi

# 2. Disable background apt-daily / unattended-upgrades timers permanently so they never fire mid-provision or on cloned snapshots
if command -v "${SYSTEMCTL:-systemctl}" >/dev/null 2>&1
then
	"${SYSTEMCTL:-systemctl}" disable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
fi

# 3. Wait up to 180s for any already-running apt-daily / unattended-upgrades process to finish
if [ -e /var/lib/dpkg/lock-frontend ]
then
	exec 8>/var/lib/dpkg/lock-frontend
	if ! "${FLOCK}" -n 8
	then
		"${PRINTF:-printf}" "Waiting for background apt/unattended-upgrades process to release dpkg lock...\n"
		if ! "${FLOCK}" -w "${EXTERNAL_LOCK_TIMEOUT}" -x 8
		then
			die "Timed out waiting for /var/lib/dpkg/lock-frontend after ${EXTERNAL_LOCK_TIMEOUT}s."
		fi
	fi
	exec 8>&-
fi

# 4. Repair any interrupted dpkg state and suppress man-db / doc unpack overhead
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export INITRD=No

if [ ! -f /etc/dpkg/dpkg.cfg.d/01_nodoc ]
then
	"${MKDIR:-mkdir}" -p /etc/dpkg/dpkg.cfg.d
	"${CAT:-cat}" > /etc/dpkg/dpkg.cfg.d/01_nodoc <<'EOF'
path-exclude /usr/share/man/*
path-exclude /usr/share/doc/*
path-include /usr/share/doc/*/copyright
EOF
	"${RM:-rm}" -f /var/lib/man-db/auto-update
	if [ -n "${DEBCONF_SET_SELECTIONS}" ] && command -v "${DEBCONF_SET_SELECTIONS}" >/dev/null 2>&1
	then
		"${PRINTF:-printf}" 'man-db man-db/auto-update boolean false\n' | "${DEBCONF_SET_SELECTIONS}" 2>/dev/null || true
	fi
fi

run_with_eatmydata "${DPKG}" --configure -a </dev/null >/dev/null 2>&1 || true

# Map nala-specific subcommands when falling back to apt-get
case "${PKG_MGR}" in
	*apt-get)
		if [ "$1" = "full-upgrade" ]
		then
			shift
			set -- dist-upgrade "$@"
		fi
		;;
esac

# Ensure -y is passed for mutating actions so stdin EOF never aborts a prompt
case "$1" in
	install|upgrade|dist-upgrade|full-upgrade|remove|purge|autoremove)
		HAS_YES=0
		for ARG in "$@"
		do
			case "${ARG}" in
				-y|--yes|--assume-yes)
					HAS_YES=1
					;;
			esac
		done
		if [ "${HAS_YES}" -eq 0 ]
		then
			set -- "$@" -y
		fi
		;;
esac

# 5. Execute package manager with safe argument forwarding and self-healing retries
ATTEMPT=1
LAST_STATUS=1

while [ "${ATTEMPT}" -le "${MAX_RETRIES}" ]
do
	"${PRINTF:-printf}" "Executing: %s %s (attempt %s/%s)\n" "${PKG_MGR}" "$*" "${ATTEMPT}" "${MAX_RETRIES}"
	LAST_STATUS=0

	case "$1" in
		install|upgrade|dist-upgrade|full-upgrade)
			run_with_eatmydata "${PKG_MGR}" "$@" \
				-o Dpkg::Options::="--force-confdef" \
				-o Dpkg::Options::="--force-confold" \
				</dev/null || LAST_STATUS=$?
			;;
		*)
			run_with_eatmydata "${PKG_MGR}" "$@" </dev/null || LAST_STATUS=$?
			;;
	esac

	if [ "${LAST_STATUS}" -eq 0 ]
	then
		exit 0
	fi

	"${PRINTF:-printf}" "Warning: '%s %s' failed (attempt %s/%s, exit code: %s).\n" "${PKG_MGR}" "$*" "${ATTEMPT}" "${MAX_RETRIES}" "${LAST_STATUS}" >&2

	if [ "${ATTEMPT}" -lt "${MAX_RETRIES}" ]
	then
		"${PRINTF:-printf}" "Repairing dpkg state and refreshing package lists before retry...\n" >&2
		run_with_eatmydata "${DPKG}" --configure -a </dev/null >/dev/null 2>&1 || true
		"${PKG_MGR}" update </dev/null >/dev/null 2>&1 || true
		"${SLEEP}" "${RETRY_DELAY}"
	fi

	ATTEMPT=$(( ATTEMPT + 1 ))
done

# 6. Fall back to apt-get if nala hit a cross-repo dependency resolver issue
case "${PKG_MGR}" in
	*nala)
		case "$1" in
			install|upgrade|dist-upgrade|full-upgrade|remove|purge|autoremove)
				"${PRINTF:-printf}" "Warning: '%s %s' failed — falling back to apt-get...\n" "${PKG_MGR}" "$*" >&2
				if [ "$1" = "full-upgrade" ]
				then
					shift
					set -- dist-upgrade "$@"
				fi
				run_with_eatmydata "${APT_GET:-apt-get}" \
					-o Dpkg::Options::="--force-unsafe-io" \
					-o Dpkg::Options::="--force-confmiss" \
					-o Dpkg::Options::="--force-confdef" \
					-o Dpkg::Options::="--force-confold" \
					"$@" </dev/null && exit 0
				;;
		esac
		;;
esac

"${PRINTF:-printf}" "ERROR: '%s %s' failed after %s attempts.\n" "${PKG_MGR}" "$*" "${MAX_RETRIES}" >&2
exit "${LAST_STATUS}"
