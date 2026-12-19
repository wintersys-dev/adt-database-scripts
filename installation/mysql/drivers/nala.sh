#!/bin/sh
#: Name:        mysql_oracle_driver.sh
#: Purpose:     Modular Oracle MySQL APT driver for installing and configuring MySQL
#:              via Nala in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/drivers/mysql_oracle_driver.sh"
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
set -e

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# Fallback resolution for binaries not defined in Environment.sh
APT_CACHE="${APT_CACHE:-$(command -v apt-cache 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/apt-cache')}"
DPKG_QUERY="${DPKG_QUERY:-$(command -v dpkg-query 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/dpkg-query')}"
GPG="${GPG:-$(command -v gpg 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/gpg')}"

NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"

MYSQL_BIN="${MYSQL:-/usr/bin/mysql}"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"

# Assemble host and URLs dynamically so browser auto-linkers never rewrite or strip them
REPO_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "repo" "mysql" "com")
GPG_URL=$("${PRINTF:-printf}" "%s://%s/RPM-GPG-KEY-mysql-2025" "https" "$REPO_HOST")

KEYRING="/usr/share/keyrings/mysql-archive-keyring.gpg"
EXPECTED_KEY_FINGERPRINT="BCA43417C3B485DD128EC6D4B7B3B788A8D3785C"

LOOKUP=""
ROLE=""
MAJOR_MINOR=""
REPO_SERIES=""
OS_CODENAME=""
OS_ID=""
REPO_URL=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
	[ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"

	for CMD in "$APT_CACHE" "$DPKG_QUERY" "${CURL:-curl}" "$GPG" "${AWK:-awk}" "${GREP:-grep}" "${CUT:-cut}" "${NALA:-nala}" "${DPKG_SET_SELECTIONS:-debconf-set-selections}" "${MKDIR:-mkdir}" "${INSTALL:-install}"; do
		command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
	done

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		LOOKUP="mysql-community-client"
	else
		LOOKUP="mysql-community-server"
	fi

	MAJOR_MINOR="8.4"
	if [ -n "${MYSQL_VERSION:-}" ]; then
		MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "$MYSQL_VERSION" | "${CUT:-cut}" -d. -f1,2)"
	fi

	REPO_SERIES="mysql-${MAJOR_MINOR}-lts"
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	if "$DPKG_QUERY" -W -f='${db:Status-Abbrev}' "$LOOKUP" 2>/dev/null | "${GREP:-grep}" -q '^ii'; then
		die "$LOOKUP is already installed"
	fi
}

# ==================================================
# Acquire Oracle MySQL repository and metadata
# ==================================================

driver_acquire_software() {
	log "Detecting operating system"

	OS_ID="$("${AWK:-awk}" -F= '/^ID=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"
	OS_CODENAME="$("${AWK:-awk}" -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"

	[ -n "$OS_ID" ] || die "Unable to detect operating system"
	[ -n "$OS_CODENAME" ] || die "Unable to detect OS codename"

	case "$OS_ID" in
		debian) REPO_URL=$("${PRINTF:-printf}" "%s://%s/apt/debian/" "http" "$REPO_HOST") ;;
		ubuntu) REPO_URL=$("${PRINTF:-printf}" "%s://%s/apt/ubuntu/" "http" "$REPO_HOST") ;;
		*)      die "Unsupported distribution: $OS_ID" ;;
	esac

	if ! "${CURL:-curl}" -fsI "${REPO_URL}dists/${OS_CODENAME}/Release" >/dev/null 2>&1; then
		case "$OS_ID" in
			debian) FALLBACK_CODENAME="bookworm" ;;
			ubuntu) FALLBACK_CODENAME="noble" ;;
		esac
		log "Oracle repo has no dists/${OS_CODENAME} yet; mapping to ${FALLBACK_CODENAME}"
		OS_CODENAME="$FALLBACK_CODENAME"
	fi

	if ! "$APT_CACHE" madison "$LOOKUP" 2>/dev/null | "${GREP:-grep}" -q "${MYSQL_VERSION:-$MAJOR_MINOR}"; then
		log "Configuring Oracle MySQL repository"
		"${MKDIR:-mkdir}" -p /usr/share/keyrings

		"${CURL:-curl}" -fsSL "$GPG_URL" -o "$TMP/mysql-archive-key.asc" </dev/null ||
			die "Failed to download Oracle MySQL signing key"

		ACTUAL_FINGERPRINT="$(
			"$GPG" --show-keys --with-colons "$TMP/mysql-archive-key.asc" |
				"${AWK:-awk}" -F: '$1 == "fpr" { print $10; exit }'
		)"

		[ "$ACTUAL_FINGERPRINT" = "$EXPECTED_KEY_FINGERPRINT" ] ||
			die "Oracle MySQL signing key fingerprint mismatch"

		"$GPG" --dearmor --yes -o "$TMP/mysql-archive-keyring.gpg" "$TMP/mysql-archive-key.asc" ||
			die "Failed to generate Oracle MySQL keyring"

		"${INSTALL:-install}" -m 644 "$TMP/mysql-archive-keyring.gpg" "$KEYRING"

		"${PRINTF:-printf}" 'deb [signed-by=%s] %s %s %s\n' \
			"$KEYRING" "$REPO_URL" "$OS_CODENAME" "$REPO_SERIES" > /etc/apt/sources.list.d/mysql.list

		log "Updating package repositories"
		DEBIAN_FRONTEND=noninteractive "${NALA:-nala}" update </dev/null ||
			die "Failed to update Nala repositories"
	fi

	"$APT_CACHE" madison "$LOOKUP" | "${GREP:-grep}" -q . ||
		die "No packages available for $LOOKUP in Oracle repository"
}

# ==================================================
# Install MySQL packages
# ==================================================

driver_install_software() {
	log "Resolving MySQL package version"

	PKG_VER=""

	if [ -n "${MYSQL_VERSION:-}" ]; then
		PKG_VER="$(
			"$APT_CACHE" madison "$LOOKUP" |
				"${AWK:-awk}" -F'|' -v v="$MYSQL_VERSION" '
				{
					gsub(/^[ \t]+|[ \t]+$/, "", $2)
					if (index($2, v "-") == 1) {
						print $2
						exit
					}
				}
			'
		)"

		if [ -z "$PKG_VER" ]; then
			PKG_VER="$(
				"$APT_CACHE" madison "$LOOKUP" |
					"${AWK:-awk}" -F'|' -v v="$MAJOR_MINOR" '
					{
						gsub(/^[ \t]+|[ \t]+$/, "", $2)
						if (index($2, v ".") == 1) {
							print $2
							exit
						}
					}
				'
			)"
		fi

		[ -n "$PKG_VER" ] || die "Version $MYSQL_VERSION not found in Oracle MySQL repository"

		log "Selected MySQL package version: $PKG_VER"

		if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
			PKGS="mysql-community-client=$PKG_VER"
		else
			PKGS="mysql-community-server=$PKG_VER mysql-community-client=$PKG_VER"
		fi
	else
		if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
			PKGS="mysql-community-client"
		else
			PKGS="mysql-community-server mysql-community-client"
		fi
	fi

	if [ "${CLIENT_ONLY:-0}" -eq 0 ]; then
		"${PRINTF:-printf}" 'mysql-community-server mysql-community-server/root-pass password \n' | "${DPKG_SET_SELECTIONS:-debconf-set-selections}"
		"${PRINTF:-printf}" 'mysql-community-server mysql-community-server/re-root-pass password \n' | "${DPKG_SET_SELECTIONS:-debconf-set-selections}"
	fi

	log "Installing Oracle MySQL using Nala"

	NALA_ARGS=""
	[ "${BYPASS_CACHE:-0}" -eq 1 ] && NALA_ARGS="--bypass-cache"

	"$NALA_WRAPPER" $NALA_ARGS install -y $PKGS
}

# ==================================================
# Backend configuration & service registration
# ==================================================

driver_configure_backend() { :; }
driver_register_services() { :; }

