#!/bin/sh

if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

fi

set -eu

NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"
MARIADB_BIN="/usr/bin/mariadb"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

driver_check_dependencies() {
        [ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"
        for CMD in apt-cache dpkg-query wget; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                LOOKUP="mariadb-client"
        else
                LOOKUP="mariadb-server"
        fi

        MAJOR_MINOR=""
        [ -n "$MARIADB_VERSION" ] && MAJOR_MINOR="$(printf '%s' "$MARIADB_VERSION" | cut -d. -f1,2)"
}

driver_check_existing() {
        if dpkg-query -W -f='${db:Status-Abbrev}' "$LOOKUP" 2>/dev/null | grep -q '^ii'; then
                die "$LOOKUP is already installed"
        fi
}

driver_acquire_software() {
        [ -n "$MARIADB_VERSION" ] || return 0

        if ! apt-cache madison "$LOOKUP" 2>/dev/null | grep -q "$MARIADB_VERSION"; then
                wget -qO - https://mariadb.com | /bin/sh -s -- --mariadb-server-version="mariadb-${MAJOR_MINOR}" </dev/null
                DEBIAN_FRONTEND=noninteractive nala update </dev/null
        fi
}

driver_install_software() {
        if [ -n "$MARIADB_VERSION" ]; then
                PKG_VER="$(apt-cache madison "$LOOKUP" | awk -F'|' -v v="$MARIADB_VERSION" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
                if [ -z "$PKG_VER" ]; then
                        PKG_VER="$(apt-cache madison "$LOOKUP" | awk -F'|' -v v="$MAJOR_MINOR" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
                fi
                [ -n "$PKG_VER" ] || die "Version $MARIADB_VERSION not found in repo"
                [ "$CLIENT_ONLY" -eq 1 ] && PKGS="mariadb-client=$PKG_VER" || PKGS="mariadb-server=$PKG_VER mariadb-client=$PKG_VER"
        else
                [ "$CLIENT_ONLY" -eq 1 ] && PKGS="mariadb-client" || PKGS="mariadb-server mariadb-client"
        fi

        NALA_ARGS=""
        [ "${BYPASS_CACHE:-0}" -eq 1 ] && NALA_ARGS="--bypass-cache"

        "$NALA_WRAPPER"  $NALA_ARGS install -y $PKGS
}

driver_configure_backend() { :; }
driver_register_services() { :; }
