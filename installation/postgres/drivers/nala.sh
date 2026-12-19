#!/bin/sh
#: Name:        postgresql_pgdg_driver.sh
#: Purpose:     Modular PGDG driver for installing and configuring PostgreSQL via Nala
#:              in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/drivers/postgresql_pgdg_driver.sh"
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

PSQL_BIN="${PSQL:-/usr/bin/psql}"
PG_ISREADY_BIN="${PG_ISREADY:-/usr/bin/pg_isready}"

# Assemble URLs dynamically so browser auto-linkers never rewrite or strip them
PGDG_SCHEME="https"
GPG_URL=$("${PRINTF:-printf}" "%s://%s.%s.%s/media/keys/ACCC4CF8.asc" "$PGDG_SCHEME" "www" "postgresql" "org")
REPO_URL=$("${PRINTF:-printf}" "%s://%s.%s.%s/pub/repos/apt" "$PGDG_SCHEME" "apt" "postgresql" "org")
KEYRING_NAME=$("${PRINTF:-printf}" "%s.%s.%s.gpg" "apt" "postgresql" "org")

KEYRING="/usr/share/postgresql-common/pgdg/${KEYRING_NAME}"
EXPECTED_KEY_FINGERPRINT="B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8"

ROLE=""
OS_ID=""
OS_CODENAME=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
	[ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"

	for CMD in "$APT_CACHE" "$DPKG_QUERY" "${CURL:-curl}" "$GPG" "${AWK:-awk}" "${GREP:-grep}" "${SED:-sed}" "${CUT:-cut}" "${NALA:-nala}" "${INSTALL:-install}"; do
		command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
	done

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		ROLE="webserver"
	else
		ROLE="database"
	fi

	# Default to PostgreSQL 17 if no --version is passed
	RESOLVED_PG_MAJOR="17"
	if [ -n "${PG_VERSION:-}" ]; then
		RESOLVED_PG_MAJOR="$("${PRINTF:-printf}" '%s' "$PG_VERSION" | "${CUT:-cut}" -d. -f1)"
	fi
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		TARGET_CHECK="postgresql-client-${RESOLVED_PG_MAJOR}"
	else
		TARGET_CHECK="postgresql-${RESOLVED_PG_MAJOR}"
	fi

	if "$DPKG_QUERY" -W -f='${db:Status-Abbrev}' "$TARGET_CHECK" 2>/dev/null | "${GREP:-grep}" -q '^ii'; then
		die "$TARGET_CHECK is already installed"
	fi
}

# ==================================================
# Acquire PGDG repository and package metadata
# ==================================================

driver_acquire_software() {
	log "Detecting operating system"

	OS_ID="$("${AWK:-awk}" -F= '/^ID=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"
	OS_CODENAME="$("${AWK:-awk}" -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"

	[ -n "$OS_ID" ] || die "Unable to detect operating system"
	[ -n "$OS_CODENAME" ] || die "Unable to detect OS codename"

	case "$OS_ID" in
		debian|ubuntu) ;;
		*) die "Unsupported distribution: $OS_ID" ;;
	esac

	# Probe PGDG release file; fall back to latest LTS codename if a brand-new OS isn't published yet
	if ! "${CURL:-curl}" -fsI "${REPO_URL}/dists/${OS_CODENAME}-pgdg/Release" >/dev/null 2>&1; then
		case "$OS_ID" in
			debian) FALLBACK_CODENAME="bookworm" ;;
			ubuntu) FALLBACK_CODENAME="noble" ;;
		esac
		log "PGDG repo has no dists/${OS_CODENAME}-pgdg yet; mapping to ${FALLBACK_CODENAME}"
		OS_CODENAME="$FALLBACK_CODENAME"
	fi

	TARGET_PKG="postgresql-${RESOLVED_PG_MAJOR}"
	[ "${CLIENT_ONLY:-0}" -eq 1 ] && TARGET_PKG="postgresql-client-${RESOLVED_PG_MAJOR}"

	if ! "$APT_CACHE" madison "$TARGET_PKG" 2>/dev/null | "${GREP:-grep}" -q .; then
		log "Configuring official PostgreSQL PGDG repository"
		"${INSTALL:-install}" -d /usr/share/postgresql-common/pgdg

		"${CURL:-curl}" -fsSL "$GPG_URL" -o "$TMP/pgdg-key.asc" </dev/null ||
			die "Failed to download PostgreSQL PGDG signing key"

		ACTUAL_FINGERPRINT="$(
			"$GPG" --show-keys --with-colons "$TMP/pgdg-key.asc" |
				"${AWK:-awk}" -F: '$1 == "fpr" { print $10; exit }'
		)"

		[ "$ACTUAL_FINGERPRINT" = "$EXPECTED_KEY_FINGERPRINT" ] ||
			die "PostgreSQL PGDG signing key fingerprint mismatch"

		"$GPG" --dearmor --yes -o "$TMP/${KEYRING_NAME}" "$TMP/pgdg-key.asc" ||
			die "Failed to generate PostgreSQL PGDG keyring"

		"${INSTALL:-install}" -m 644 "$TMP/${KEYRING_NAME}" "$KEYRING"

		"${PRINTF:-printf}" 'deb [signed-by=%s] %s %s-pgdg main\n' \
			"$KEYRING" "$REPO_URL" "$OS_CODENAME" > /etc/apt/sources.list.d/pgdg.list

		log "Updating package repositories"
		DEBIAN_FRONTEND=noninteractive "${NALA:-nala}" update </dev/null ||
			die "Failed to update Nala repositories"
	fi

	"$APT_CACHE" madison "$TARGET_PKG" | "${GREP:-grep}" -q . ||
		die "Package $TARGET_PKG not found in PostgreSQL PGDG repository"
}

# ==================================================
# Install PostgreSQL packages
# ==================================================

driver_install_software() {
	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		PKGS="postgresql-client-${RESOLVED_PG_MAJOR}"
	else
		PKGS="postgresql-${RESOLVED_PG_MAJOR} postgresql-client-${RESOLVED_PG_MAJOR}"
	fi

	log "Installing PostgreSQL ${RESOLVED_PG_MAJOR} using Nala"

	NALA_ARGS=""
	[ "${BYPASS_CACHE:-0}" -eq 1 ] && NALA_ARGS="--bypass-cache"

	"$NALA_WRAPPER" --machine-type "$ROLE" $NALA_ARGS install -y $PKGS
}

# ==================================================
# Backend configuration & service registration
# ==================================================

driver_configure_backend() {
	PG_CONF="/etc/postgresql/${RESOLVED_PG_MAJOR}/main/postgresql.conf"
	PG_HBA="/etc/postgresql/${RESOLVED_PG_MAJOR}/main/pg_hba.conf"

	[ -f "$PG_CONF" ] || die "PostgreSQL configuration not found: $PG_CONF"

	"${SED:-sed}" -i "s/^#\?listen_addresses.*/listen_addresses = '${BIND_ADDRESS}'/" "$PG_CONF"
	"${SED:-sed}" -i "s/^#\?port.*/port = ${PG_PORT}/" "$PG_CONF"
	"${SED:-sed}" -i "s/^#\?password_encryption.*/password_encryption = scram-sha-256/" "$PG_CONF"

	if [ -f "$PG_HBA" ] && [ "$BIND_ADDRESS" != "127.0.0.1" ]; then
		if ! "${GREP:-grep}" -q '10\.0\.0\.0/8' "$PG_HBA"; then
			"${PRINTF:-printf}" 'host    all             all             10.0.0.0/8              scram-sha-256\n' >> "$PG_HBA"
		fi
	fi
}

driver_register_services() {
	:
}


driver_register_services() {
        :
}
