NIX_WRAPPER="${HOME}/installation/nix_wrapper.sh"
MARIADB_BIN="/usr/local/bin/mariadb"
MARIADBD_BIN="/usr/local/bin/mariadbd"
MARIADB_ADMIN_BIN="/usr/local/bin/mariadb-admin"

driver_check_dependencies() {
        [ -x "$NIX_WRAPPER" ] || die "Missing nix_wrapper.sh: $NIX_WRAPPER"
        command -v readlink >/dev/null 2>&1 || die "Missing readlink"
}

driver_check_existing() {
        [ "$CLIENT_ONLY" -eq 1 ] || [ ! -e "$UNIT" ] || die "Existing service: $UNIT"
}

driver_acquire_software() {
        [ "$CLIENT_ONLY" -eq 1 ] && { ATTR="mariadb-client"; ROLE="webserver"; } || { ATTR="mariadb"; ROLE="database"; }

        if [ -n "$MARIADB_VERSION" ]; then
                COMPACT="$(printf '%s' "$MARIADB_VERSION" | cut -d. -f1,2 | tr -d '.')"
                "$NIX_WRAPPER" --machine-type "$ROLE" install "${ATTR}_${COMPACT}" 2>/dev/null ||
                        "$NIX_WRAPPER" --machine-type "$ROLE" install "$ATTR"
        else
                "$NIX_WRAPPER" --machine-type "$ROLE" install "$ATTR"
        fi
}

driver_install_software() {
        chmod 755 /nix /nix/store 2>/dev/null || true
        for LINK in /usr/local/bin/mariadb* /usr/local/bin/mysql*; do
                [ -L "$LINK" ] || continue
                TARGET="$(readlink -f "$LINK" 2>/dev/null || true)"
                case "$TARGET" in /nix/store/*) ln -sf "$TARGET" "$LINK" ;; esac
        done
}

driver_configure_backend() {
        STORE_DIR="$(dirname "$(dirname "$(readlink -f "$MARIADBD_BIN")")")"
        cat >> "$CONFIG_FILE" <<EOF
user = mysql
basedir = $STORE_DIR
datadir = $DATADIR
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
plugin-dir = $STORE_DIR/lib/plugin
log-error = $LOGDIR/error.log
EOF
        /usr/local/bin/mariadb-install-db --defaults-file=/etc/mysql/my.cnf --basedir="$STORE_DIR" \
                --user=mysql --datadir="$DATADIR" --auth-root-authentication-method=socket --skip-test-db
}

driver_register_services() {
        cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB Database Server (Nix)
After=network.target
[Service]
Type=simple
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/local/bin/mariadbd --defaults-file=/etc/mysql/my.cnf
Restart=on-failure
RestartSec=5
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
EOF
        chmod 644 "$UNIT"
}
