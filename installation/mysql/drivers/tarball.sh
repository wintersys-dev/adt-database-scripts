BASE="/opt/mysql"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"
MYSQL_BIN="/usr/bin/mysql"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"

driver_check_dependencies() {
        [ -n "$MYSQL_VERSION" ] || die "--version is required for --driver tarball (e.g. 8.4.4)"
        for CMD in wget tar xz md5sum ldconfig; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done
        MAJOR_MINOR="$(printf '%s' "$MYSQL_VERSION" | cut -d. -f1,2)"
        RELEASE_NAME="mysql-${MYSQL_VERSION}-linux-glibc2.28-${ARCH}"
        RELEASE_DIR="$RELEASES/$RELEASE_NAME"
        ARCHIVE="${RELEASE_NAME}.tar.xz"
        URL="https://cdn.mysql.com/archives/mysql-${MAJOR_MINOR}"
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

                if [ "$BYPASS_CACHE" -eq 0 ]; then
                        if "$DS_OPS/GetFromDatastore.sh" "software-cache" "$ARCHIVE" "$TMP" >/dev/null 2>&1 && [ -s "$TMP/$ARCHIVE" ]; then
                                log "S3 cache HIT: $ARCHIVE"
                                return 0
                        fi
                else
                        log "Bypassing S3 cache read (--bypass-cache)"
                fi
        fi

        log "Downloading $ARCHIVE and MD5 manifest"
        wget --spider -q "$URL/$ARCHIVE" || die "Archive not found on mirror: $URL/$ARCHIVE"
        wget -q -O "$TMP/${ARCHIVE}.md5" "$URL/${ARCHIVE}.md5" || die "Failed to download ${ARCHIVE}.md5"
        EXPECTED_MD5="$(awk '{print $1; exit}' "$TMP/${ARCHIVE}.md5")"
        [ -n "$EXPECTED_MD5" ] || die "Checksum not found in ${ARCHIVE}.md5"

        wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" || die "Download failed: $ARCHIVE"
        printf '%s  %s\n' "$EXPECTED_MD5" "$TMP/$ARCHIVE" | md5sum -c - || die "MD5 verification failed"

        # Strictly write-once: only upload if the object does not already exist in S3
        if [ -n "$DS_OPS" ] && [ -x "$DS_OPS/PutToDatastore.sh" ]; then
                mkdir -p "$TMP/probe"
                if ! "$DS_OPS/GetFromDatastore.sh" "software-cache" "$ARCHIVE" "$TMP/probe" >/dev/null 2>&1 || [ ! -s "$TMP/probe/$ARCHIVE" ]; then
                        "$DS_OPS/PutToDatastore.sh" "software-cache" "$TMP/$ARCHIVE" root distributed no >/dev/null 2>&1 &
                        CACHE_UPLOAD_PID=$!
                fi
                rm -rf "$TMP/probe"
        fi
}

driver_install_software() {
        if [ "$CLIENT_ONLY" -eq 1 ]; then
                mkdir -p "$RELEASE_DIR"
                xz -dc "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASE_DIR" --strip-components=1 \
                        --wildcards '*/bin/mysql' '*/bin/mysqladmin' '*/bin/mysqldump' '*/bin/mysqlcheck' '*/lib/*'
        else
                mkdir -p "$RELEASES"
                xz -dc "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASES"
        fi

        chown -R root:root "$RELEASE_DIR"
        chmod -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
        ln -sfn "$RELEASE_DIR" "$CURRENT"

        if [ -d "$CURRENT/lib" ]; then
                printf '%s\n' "$CURRENT/lib" > /etc/ld.so.conf.d/mysql.conf
                ldconfig
        fi

        ln -sf "$CURRENT/bin/mysql" /usr/bin/mysql
        ln -sf "$CURRENT/bin/mysqladmin" /usr/bin/mysqladmin
        ln -sf "$CURRENT/bin/mysqldump" /usr/bin/mysqldump
        ln -sf "$CURRENT/bin/mysqlcheck" /usr/bin/mysqlcheck

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                ln -sf "$CURRENT/bin/mysqld" /usr/sbin/mysqld
        fi
}

driver_configure_backend() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0
        cat >> "$CONFIG_FILE" <<EOF
user = mysql
basedir = $CURRENT
datadir = $DATADIR
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
log-error = $LOGDIR/error.log
EOF
        "$CURRENT/bin/mysqld" --defaults-file=/etc/mysql/my.cnf --initialize-insecure --user=mysql --datadir="$DATADIR"
}

driver_register_services() {
        cat > "$UNIT" <<'EOF'
[Unit]
Description=Oracle MySQL Community Server
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mysqld --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
        chmod 644 "$UNIT"
}
