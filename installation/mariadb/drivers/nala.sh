#!/bin/sh
#: Name:        nala.sh
#: Purpose:     Modular MariaDB APT driver for installing and configuring MariaDB
#:              via Nala in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#: Requires:    ca-certificates curl gnupg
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

APT_CACHE="${APT_CACHE:-$(command -v apt-cache 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/apt-cache')}"
DPKG_QUERY="${DPKG_QUERY:-$(command -v dpkg-query 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/dpkg-query')}"
GPG="${GPG:-$(command -v gpg 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/gpg')}"

DRIVER_DIR="${DRIVER_DIR:-${HOME}/installation/mariadb/drivers}"
NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"

MARIADB_BIN="${MARIADB:-/usr/bin/mariadb}"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

# Assemble MariaDB repository & signing key URLs dynamically
MARIADB_SCHEME="https"
KEY_HOST="$("${PRINTF:-printf}" "%s.%s" "mariadb" "org")"
DEB_HOST="$("${PRINTF:-printf}" "%s.%s.%s" "deb" "mariadb" "org")"
GPG_URL="$("${PRINTF:-printf}" "%s://%s/mariadb_release_signing_key.pgp" "${MARIADB_SCHEME}" "${KEY_HOST}")"

KEYRING="/usr/share/keyrings/mariadb-archive-keyring.gpg"
EXPECTED_KEY_FINGERPRINT="177F4010FE56CA3336300305F1656F24C74CD1D8"

LOOKUP=""
MAJOR_MINOR=""
OS_ID=""
OS_CODENAME=""
REPO_URL=""

driver_check_dependencies() {
	[ -x "${NALA_WRAPPER}" ] || die "Missing or non-executable nala_wrapper.sh: ${NALA_WRAPPER}"

	for CMD in "${APT_CACHE}" "${DPKG_QUERY}" "${CURL:-curl}" "${GPG}" "${AWK:-awk}" "${GREP:-grep}" "${CUT:-cut}" "${MKDIR:-mkdir}" "${INSTALL:-install}"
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

driver_check_existing() {
	if "${DPKG_QUERY}" -W -f='${db:Status-Abbrev}' "${LOOKUP}" 2>/dev/null | "${GREP:-grep}" -q '^ii'
	then
		die "${LOOKUP} is already installed"
	fi
}
driver_acquire_software() {
	[ -n "${MARIADB_VERSION:-}" ] || return 0

	if ! "${APT_CACHE}" madison "${LOOKUP}" 2>/dev/null | "${GREP:-grep}" -q "${MARIADB_VERSION}"
	then
		WORK_DIR="${TMP:-/tmp}"

		log "Detecting operating system"
		OS_ID="$("${AWK:-awk}" -F= '/^ID=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"
		OS_CODENAME="$("${AWK:-awk}" -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"

		[ -n "${OS_ID}" ] || die "Unable to detect operating system"
		[ -n "${OS_CODENAME}" ] || die "Unable to detect OS codename"

		case "${OS_ID}" in
			debian|ubuntu)
				REPO_URL="$("${PRINTF:-printf}" "%s://%s/%s/%s" "${MARIADB_SCHEME}" "${DEB_HOST}" "${MAJOR_MINOR}" "${OS_ID}")"
				;;
			*)
				die "Unsupported distribution: ${OS_ID}"
				;;
		esac

		if ! "${CURL:-curl}" -fsI "${REPO_URL}/dists/${OS_CODENAME}/Release" >/dev/null 2>&1
		then
			case "${OS_ID}" in
				debian)
					FALLBACK_CODENAME="bookworm"
					;;
				ubuntu)
					FALLBACK_CODENAME="noble"
					;;
			esac
			log "MariaDB repo has no dists/${OS_CODENAME} yet; mapping to ${FALLBACK_CODENAME}"
			OS_CODENAME="${FALLBACK_CODENAME}"
		fi

		log "Configuring official MariaDB ${MAJOR_MINOR} repository"
		"${MKDIR:-mkdir}" -p /usr/share/keyrings

		"${CURL:-curl}" -fsSL "${GPG_URL}" -o "${WORK_DIR}/mariadb-release-key.pgp" </dev/null || die "Failed to download MariaDB signing key"

		ACTUAL_FINGERPRINT="$(
			"${GPG}" --show-keys --with-colons "${WORK_DIR}/mariadb-release-key.pgp" |
				"${AWK:-awk}" -F: '$1 == "fpr" { print $10; exit }'
		)"

		[ "${ACTUAL_FINGERPRINT}" = "${EXPECTED_KEY_FINGERPRINT}" ] || die "MariaDB signing key fingerprint mismatch"

		"${GPG}" --dearmor --yes -o "${WORK_DIR}/mariadb-archive-keyring.gpg" "${WORK_DIR}/mariadb-release-key.pgp" || die "Failed to generate MariaDB keyring"

		"${INSTALL:-install}" -m 644 "${WORK_DIR}/mariadb-archive-keyring.gpg" "${KEYRING}"

		"${PRINTF:-printf}" 'deb [signed-by=%s] %s %s main\n' \
			"${KEYRING}" "${REPO_URL}" "${OS_CODENAME}" > /etc/apt/sources.list.d/mariadb.list

		log "Updating package repositories"
		"${NALA_WRAPPER}" update || die "Failed to update package repositories"
	fi
}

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

driver_configure_backend() {
	:
}

driver_register_services() {
	:
}







