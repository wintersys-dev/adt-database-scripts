BASE="/opt/mariadb"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"
MARIADB_BIN="/usr/bin/mariadb"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

driver_check_dependencies() {
        [ -n "$MARIADB_VERSION" ] || die "--version is required for --driver tarball"
        for CMD in wget tar sha256sum ldd; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done
        RELEASE_NAME="mariadb-${MARIADB_VERSION}-linux-systemd-${ARCH}"
        RELEASE_DIR="$RELEASES/$RELEASE_NAME"
        ARCHIVE="${RELEASE_NAME}.tar.gz"
        URL="https://archive.mariadb.org/mariadb-${MARIADB_VERSION}/bintar-linux-systemd-${ARCH}"
}

driver_check_existing() {
        [ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
        [ "$CLIENT_ONLY" -eq 1 ] || [ ! -e "$UNIT" ] || die "Existing service: $UNIT"
}

driver_acquire_software() {
        DS_OPS=""
        [ -d "$HOME/providerscripts/datastore" ] && DS_OPS="$HOME/providerscripts/datastore"
        [ -z "$DS_OPS" ] && [ -d "$HOME/services/datastore/operations" ] && DS_OPS="$HOME/services/datastore/operations"

        if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/GetFromDatastore.sh" ]; then
                "$DS_OPS/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true
                if "$DS_OPS/GetFromDatastore.sh" "software-cache" "$ARCHIVE" "$TMP" >/dev/null 2>&1 && [ -s "$TMP/$ARCHIVE" ]; then
                        log "S3 cache HIT: $ARCHIVE"
                        return 0
                fi
        fi

        log "Downloading $ARCHIVE and sha256sums.txt"
        wget -q -O "$TMP/sha256sums.txt" "$URL/sha256sums.txt" || die "Failed to download sha256sums.txt"
        EXPECTED_SHA="$(awk -v f="$ARCHIVE" '{n=$2; sub(/^\*/,"",n); sub(/^.*\//,"",n); if(n==f){print $1; exit}}' "$TMP/sha256sums.txt")"
        [ -n "$EXPECTED_SHA" ] || die "Checksum not found for $ARCHIVE"

        wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" || die "Download failed: $ARCHIVE"
        printf '%s  %s\n' "$EXPECTED_SHA" "$TMP/$ARCHIVE" | sha256sum -c - || die "SHA256 verification failed"

        if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/PutToDatastore.sh" ]; then
                "$DS_OPS/PutToDatastore.sh" "software-cache" "$TMP/$ARCHIVE" root distributed no || true
        fi
}

driver_install_software() {
        mkdir -p "$RELEASES"
        if [ "$CLIENT_ONLY" -eq 1 ]; then
                mkdir -p "$RELEASE_DIR/bin" "$RELEASE_DIR/lib"
                tar -xzf "$TMP/$ARCHIVE" -C "$TMP"
                EXTRACTED="$(find "$TMP" -maxdepth 1 -mindepth 1 -type d -name 'mariadb-*' | head -n 1)"
                mv "$EXTRACTED/bin/mariadb" "$EXTRACTED/bin/mariadb-admin" "$EXTRACTED/bin/mariadb-dump" "$EXTRACTED/bin/mariadb-check" "$RELEASE_DIR/bin/"
                mv "$EXTRACTED/lib/"* "$RELEASE_DIR/lib/" 2>/dev/null || true
        else
                tar -xzf "$TMP/$ARCHIVE" -C "$RELEASES"
        fi

        chown -R root:root "$RELEASE_DIR"
        chmod -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
        ln -s "$RELEASE_DIR" "$CURRENT"

        ln -sf "$CURRENT/bin/mariadb" /usr/bin/mariadb
        ln -sf /usr/bin/mariadb /usr/bin/mysql
        ln -sf "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
        ln -sf "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
        ln -sf "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                ln -sf "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
                ln -sf "$CURRENT/bin/mariadbd" /usr/sbin/mysqld
        fi
}

driver_configure_backend() {
        cat >> "$CONFIG_FILE" <<EOF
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

driver_register_services() {
        cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB database server
After=network.target
[Service]
Type=simple
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mariadbd --defaults-file=/etc/mysql/my.cnf
Restart=on-failure
RestartSec=5
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
EOF
        chmod 644 "$UNIT"
}
