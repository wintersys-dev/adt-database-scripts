NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"
MARIADB_BIN="/usr/bin/mariadb"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

driver_check_dependencies() {
        [ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"
        command -v apt-cache >/dev/null 2>&1 || die "Missing apt-cache"
}

driver_check_existing() {
        if [ "$CLIENT_ONLY" -eq 0 ] && dpkg-query -W -f='${db:Status-Abbrev}' mariadb-server 2>/dev/null | grep -q '^ii'; then
                die "mariadb-server is already installed"
        fi
}

driver_acquire_software() {
        if [ -n "$MARIADB_VERSION" ]; then
                MAJOR_MINOR="$(printf '%s' "$MARIADB_VERSION" | cut -d. -f1,2)"
                wget -qO - https://mariadb.com | /bin/sh -s -- --mariadb-server-version="mariadb-${MAJOR_MINOR}" </dev/null
                DEBIAN_FRONTEND=noninteractive nala update </dev/null
        fi
}

driver_install_software() {
        [ "$CLIENT_ONLY" -eq 1 ] && { LOOKUP="mariadb-client"; ROLE="webserver"; } || { LOOKUP="mariadb-server"; ROLE="database"; }

        if [ -n "$MARIADB_VERSION" ]; then
                PKG_VER="$(apt-cache madison "$LOOKUP" | awk -F'|' -v v="$MARIADB_VERSION" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
                if [ -z "$PKG_VER" ]; then
                        MAJOR_MINOR="$(printf '%s' "$MARIADB_VERSION" | cut -d. -f1,2)"
                        PKG_VER="$(apt-cache madison "$LOOKUP" | awk -F'|' -v v="$MAJOR_MINOR" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
                fi
                [ -n "$PKG_VER" ] || die "Version $MARIADB_VERSION not found in repo"
                [ "$CLIENT_ONLY" -eq 1 ] && PKGS="mariadb-client=$PKG_VER" || PKGS="mariadb-server=$PKG_VER mariadb-client=$PKG_VER"
        else
                [ "$CLIENT_ONLY" -eq 1 ] && PKGS="mariadb-client" || PKGS="mariadb-server mariadb-client"
        fi

        "$NALA_WRAPPER" --machine-type "$ROLE" install -y $PKGS
}

driver_configure_backend() { :; }
driver_register_services() { :; }
