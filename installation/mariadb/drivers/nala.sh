#!/bin/sh
#: Name:        nala.sh
#: Purpose:     Modular MariaDB APT driver for installing and configuring MariaDB
#:              via Nala in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/mariadb/drivers/nala.sh"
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
APT_CACHE="${APT_CACHE:-$(command -v apt-cache 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/apt-cache')}"
DPKG_QUERY="${DPKG_QUERY:-$(command -v dpkg-query 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/dpkg-query')}"

DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mariadb/drivers}"
NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
MARIADB_BIN="${MARIADB:-/usr/bin/mariadb}"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

# Assemble MariaDB repository setup URL dynamically so browser auto-linkers never truncate it
MARIADB_SCHEME="https"
REPO_SETUP_URL="$("${PRINTF:-printf}" "%s://%s.%s.%s/downloads/mariadb/mariadb_repo_setup" "${MARIADB_SCHEME}" "r" "mariadb" "com")"
MARIADB_REPO_SETUP_SHA256="${MARIADB_REPO_SETUP_SHA256:-}"

LOOKUP=""
MAJOR_MINOR=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
	[ -x "${NALA_WRAPPER}" ] || die "Missing or non-executable nala_wrapper.sh: ${NALA_WRAPPER}"

	for CMD in "${APT_CACHE}" "${DPKG_QUERY}" "${WGET:-wget}" "${SHA256SUM:-sha256sum}" "${HEAD:-head}" "${AWK:-awk}" "${GREP:-grep}" "${CUT:-cut}" "${NALA:-nala}"
	do
		command -v "${CMD}" >/dev/null 2>&1 || die "Missing dependency: ${CMD}"
	done

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]
	then
		LOOKUP="mariadb-client"
	else
		LOOKUP="mariadb-server"
	fi

	MAJOR_MINOR=""
	if [ -n "${MARIADB_VERSION:-}" ]
	then
		MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MARIADB_VERSION}" | "${CUT:-cut}" -d. -f1,2)"
	fi
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	if "${DPKG_QUERY}" -W -f='${db:Status-Abbrev}' "${LOOKUP}" 2>/dev/null | "${GREP:-grep}" -q '^ii'
	then
		die "${LOOKUP} is already installed"
	fi
}

# ==================================================
# Acquire MariaDB repository metadata
# ==================================================

driver_acquire_software() {
	[ -n "${MARIADB_VERSION:-}" ] || return 0

	if ! "${APT_CACHE}" madison "${LOOKUP}" 2>/dev/null | "${GREP:-grep}" -q "${MARIADB_VERSION}"
	then
		WORK_DIR="${TMP:-/tmp}"
		SETUP_SCRIPT="${WORK_DIR}/mariadb_repo_setup"

		log "Downloading mariadb_repo_setup for MariaDB ${MAJOR_MINOR}"
		"${WGET:-wget}" -q -O "${SETUP_SCRIPT}" "${REPO_SETUP_URL}" || die "Failed to download mariadb_repo_setup"
		[ -s "${SETUP_SCRIPT}" ] || die "Downloaded mariadb_repo_setup is empty"

		if [ -n "${MARIADB_REPO_SETUP_SHA256}" ]
		then
			"${PRINTF:-printf}" '%s  %s\n' "${MARIADB_REPO_SETUP_SHA256}" "${SETUP_SCRIPT}" | "${SHA256SUM:-sha256sum}" -c - || die "SHA-256 verification failed for mariadb_repo_setup"
		else
			# Sanity check that the downloaded payload is a valid MariaDB setup shell script
			"${HEAD:-head}" -n 1 "${SETUP_SCRIPT}" | "${GREP:-grep}" -q '^#!.*sh' || die "Downloaded mariadb_repo_setup does not have a valid shell shebang"
			"${GREP:-grep}" -q '^version=' "${SETUP_SCRIPT}" || die "Downloaded mariadb_repo_setup missing expected version header"
		fi

		"${CHMOD:-chmod}" 700 "${SETUP_SCRIPT}"
		/bin/sh "${SETUP_SCRIPT}" --mariadb-server-version="mariadb-${MAJOR_MINOR}" </dev/null
		DEBIAN_FRONTEND=noninteractive "${NALA:-nala}" update </dev/null
	fi
}

# ==================================================
# Install MariaDB packages
# ==================================================

driver_install_software() {
	set -- install -y

	if [ -n "${MARIADB_VERSION:-}" ]
	then
		PKG_VER="$("${APT_CACHE}" madison "${LOOKUP}" | "${AWK:-awk}" -F'|' -v v="${MARIADB_VERSION}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
		if [ -z "${PKG_VER}" ]
		then
			PKG_VER="$("${APT_CACHE}" madison "${LOOKUP}" | "${AWK:-awk}" -F'|' -v v="${MAJOR_MINOR}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
		fi
		[ -n "${PKG_VER}" ] || die "Version ${MARIADB_VERSION} not found in repo"

		if [ "${CLIENT_ONLY:-0}" -eq 1 ]
		then
			set -- "$@" "mariadb-client=${PKG_VER}"
		else
			set -- "$@" "mariadb-server=${PKG_VER}" "mariadb-client=${PKG_VER}"
		fi
	else
		if [ "${CLIENT_ONLY:-0}" -eq 1 ]
		then
			set -- "$@" "mariadb-client"
		else
			set -- "$@" "mariadb-server" "mariadb-client"
		fi
	fi

	"${NALA_WRAPPER}" "$@"
}

# ==================================================
# Backend configuration & service registration
# ==================================================

driver_configure_backend() {
	:
}

driver_register_services() {
	:
}






