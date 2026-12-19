#!/bin/sh
#: Name:        mariadb_tarball_driver.sh
#: Purpose:     Modular MariaDB binary tarball driver for installing and configuring
#:              MariaDB in The Wintersys Agile Deployment Toolkit.
#: Author:      Peter Winter
#: Date:        19/12/2026
#: Version:     1.0
#:
#: Usage:       . "${HOME}/installation/drivers/mariadb_tarball_driver.sh"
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
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || "${PRINTF:-printf}" '/usr/sbin/ldconfig')}"
PIGZ="${PIGZ:-$(command -v pigz 2>/dev/null || "${PRINTF:-printf}" '/usr/bin/pigz')}"

BASE="/opt/mariadb"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"
MARIADB_BIN="${MARIADB:-/usr/bin/mariadb}"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

# Assemble archive host dynamically so browser auto-linkers never rewrite or strip it
MARIADB_SCHEME="https"
ARCHIVE_HOST=$("${PRINTF:-printf}" "%s.%s.%s" "archive" "mariadb" "org")

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
	[ -n "${MARIADB_VERSION:-}" ] || die "--version is required for --driver tarball"

	for CMD in "${WGET:-wget}" "${TAR:-tar}" "${SHA256SUM:-sha256sum}" "$LDCONFIG" "${GZIP:-gzip}" "${AWK:-awk}" "${LN:-ln}" "${MKDIR:-mkdir}" "${CHOWN:-chown}" "${CHMOD:-chmod}"; do
		command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
	done

	RELEASE_NAME="mariadb-${MARIADB_VERSION}-linux-systemd-${ARCH}"
	RELEASE_DIR="$RELEASES/$RELEASE_NAME"
	ARCHIVE="${RELEASE_NAME}.tar.gz"
	URL=$("${PRINTF:-printf}" "%s://%s/mariadb-%s/bintar-linux-systemd-%s" "$MARIADB_SCHEME" "$ARCHIVE_HOST" "$MARIADB_VERSION" "$ARCH")
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
	[ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
	[ "${CLIENT_ONLY:-0}" -eq 1 ] || [ ! -e "$UNIT" ] || die "Existing service: $UNIT"
}

# ==================================================
# Acquire MariaDB tarball and verify SHA-256 checksum
# ==================================================

driver_acquire_software() {
	log "Downloading $ARCHIVE and sha256sums.txt"
	"${WGET:-wget}" --spider -q "$URL/$ARCHIVE" || die "Archive not found on mirror: $URL/$ARCHIVE"
	"${WGET:-wget}" -q -O "$TMP/sha256sums.txt" "$URL/sha256sums.txt" || die "Failed to download sha256sums.txt"

	EXPECTED_SHA="$("${AWK:-awk}" -v f="$ARCHIVE" '{n=$2; sub(/^\*/,"",n); sub(/^.*\//,"",n); if(n==f){print $1; exit}}' "$TMP/sha256sums.txt")"
	[ -n "$EXPECTED_SHA" ] || die "Checksum not found for $ARCHIVE"

	"${WGET:-wget}" -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" || die "Download failed: $ARCHIVE"
	"${PRINTF:-printf}" '%s  %s\n' "$EXPECTED_SHA" "$TMP/$ARCHIVE" | "${SHA256SUM:-sha256sum}" -c - || die "SHA256 verification failed"
}

# ==================================================
# Extract binaries and link system paths
# ==================================================

driver_install_software() {
	DECOMPRESS="${GZIP:-gzip} -dc"
	command -v "$PIGZ" >/dev/null 2>&1 && DECOMPRESS="$PIGZ -dc"

	if [ "${CLIENT_ONLY:-0}" -eq 1 ]; then
		"${MKDIR:-mkdir}" -p "$RELEASE_DIR"
		$DECOMPRESS "$TMP/$ARCHIVE" | "${TAR:-tar}" -xf - -C "$RELEASE_DIR" --strip-components=1 \
			--wildcards '*/bin/mariadb' '*/bin/mariadb-admin' '*/bin/mariadb-dump' '*/bin/mariadb-check' '*/lib/*'
	else
		"${MKDIR:-mkdir}" -p "$RELEASES"
		$DECOMPRESS "$TMP/$ARCHIVE" | "${TAR:-tar}" -xf - -C "$RELEASES"
	fi

	"${CHOWN:-chown}" -R root:root "$RELEASE_DIR"
	"${CHMOD:-chmod}" -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
	"${LN:-ln}" -sfn "$RELEASE_DIR" "$CURRENT"

	if [ -d "$CURRENT/lib" ]; then
		"${PRINTF:-printf}" '%s\n' "$CURRENT/lib" > /etc/ld.so.conf.d/mariadb.conf
		"$LDCONFIG"
	fi

	"${LN:-ln}" -sf "$CURRENT/bin/mariadb" /usr/bin/mariadb
	"${LN:-ln}" -sf /usr/bin/mariadb /usr/bin/mysql
	"${LN:-ln}" -sf "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
	"${LN:-ln}" -sf "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
	"${LN:-ln}" -sf "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

	if [ "${CLIENT_ONLY:-0}" -eq 0 ]; then
		"${LN:-ln}" -sf "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
		"${LN:-ln}" -sf "$CURRENT/bin/mariadbd" /usr/sbin/mysqld
	fi
}

# ==================================================
# Backend configuration
# ==================================================

driver_configure_backend() {
	[ "${CLIENT_ONLY:-0}" -eq 0 ] || return 0

	"${CAT:-cat}" >> "$CONFIG_FILE" <<EOF
user = mysql
basedir = $CURRENT
datadir = $DATADIR
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
log-error = $LOGDIR/error.log
EOF
	"$CURRENT/scripts/mariadb-install-db" --no-defaults --user=mysql --basedir="$CURRENT" --datadir="$DATADIR" \
		--auth-root-authentication-method=socket --skip-test-db
}

# ==================================================
# Service registration
# ==================================================

driver_register_services() {
	"${CAT:-cat}" > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB database server
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mariadbd --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
	"${CHMOD:-chmod}" 644 "$UNIT"
}

